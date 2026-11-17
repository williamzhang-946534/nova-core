from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text

from arvuno_core.app import create_app
from arvuno_core.config import Settings
from arvuno_core.persistence.database import DatabaseManager
from arvuno_core.persistence.memory_fts import drop_memory_fts, ensure_memory_fts
from arvuno_core.persistence.unit_of_work import SqlAlchemyUnitOfWork


def settings(tmp_path: Path) -> Settings:
    return Settings(
        _env_file=None,
        environment="test",
        api_token="test-api-token",
        data_dir=tmp_path / "data",
        log_dir=tmp_path / "logs",
        backup_dir=tmp_path / "backups",
    )


@pytest.fixture
def manager(tmp_path: Path) -> DatabaseManager:
    test_manager = DatabaseManager(settings(tmp_path))
    test_manager.initialize_database()
    yield test_manager
    test_manager.dispose()


def client_for(manager: DatabaseManager, tmp_path: Path) -> TestClient:
    app = create_app(
        settings(tmp_path),
        unit_of_work_factory=lambda: SqlAlchemyUnitOfWork(manager.session_factory),
    )
    return TestClient(app)


def memory_payload(**overrides: object) -> dict[str, object]:
    value = {
        "memory_type": "semantic",
        "title": "Household note",
        "content": "General household information.",
        "keywords": [],
        "importance": 2,
        "source_type": "user",
        "source_id": "user-statement",
        "user_confirmed": True,
        "subject_type": "household",
        "subject_id": "general",
        "predicate": "has_note",
        "object_value": {"kind": "note"},
    }
    value.update(overrides)
    return value


def create_memory(client: TestClient, payload: dict[str, object]) -> str:
    response = client.post(
        "/api/memories",
        headers={"Authorization": "Bearer test-api-token"},
        json=payload,
    )
    assert response.status_code == 201
    return response.json()["data"]["id"]


def retrieve(client: TestClient, query: str) -> dict[str, object]:
    response = client.post(
        "/api/memory-retrieval",
        headers={"Authorization": "Bearer test-api-token"},
        json={"question_type": "semantic_fact", "query": query},
    )
    assert response.status_code == 200
    return response.json()["data"]


def test_fts_hybrid_is_deterministic_and_prefers_direct_title_matches(
    manager: DatabaseManager,
    tmp_path: Path,
) -> None:
    client = client_for(manager, tmp_path)
    direct = create_memory(
        client,
        memory_payload(
            title="Nova project status",
            content="Nova project status is green and the project memory is current.",
            importance=4,
        ),
    )
    indirect = create_memory(
        client,
        memory_payload(
            title="Kitchen note",
            content="The Nova project status note also mentions project memory.",
            importance=2,
        ),
    )

    first = retrieve(client, "Nova status")
    second = retrieve(client, "Nova status")

    assert first["retrieval_strategy"] == "fts5_deterministic_hybrid"
    assert [item["id"] for item in first["memories"]] == [direct, indirect]
    assert [item["id"] for item in second["memories"]] == [item["id"] for item in first["memories"]]


def test_fts_relaxes_and_to_or_without_error(
    manager: DatabaseManager,
    tmp_path: Path,
) -> None:
    client = client_for(manager, tmp_path)
    memory_id = create_memory(
        client,
        memory_payload(
            title="Device uptime",
            content="The sensor battery backup kept the device online.",
        ),
    )

    result = retrieve(client, "backup missingtoken")

    assert result["retrieval_strategy"] == "fts5_deterministic_hybrid"
    assert [item["id"] for item in result["memories"]] == [memory_id]


def test_fts_searches_keyword_fields(
    manager: DatabaseManager,
    tmp_path: Path,
) -> None:
    client = client_for(manager, tmp_path)
    memory_id = create_memory(
        client,
        memory_payload(
            title="Climate preference",
            content="The user chose a household display setting.",
            keywords=["temperature"],
        ),
    )

    result = retrieve(client, "temperature")

    assert result["retrieval_strategy"] == "fts5_deterministic_hybrid"
    assert [item["id"] for item in result["memories"]] == [memory_id]


def test_retrieval_falls_back_when_fts_index_is_missing(
    manager: DatabaseManager,
    tmp_path: Path,
) -> None:
    client = client_for(manager, tmp_path)
    memory_id = create_memory(
        client,
        memory_payload(title="Garage door", content="The garage door is closed."),
    )
    with manager.engine.begin() as connection:
        drop_memory_fts(connection)

    result = retrieve(client, "garage door")

    assert result["retrieval_strategy"] == "bounded_lexical_hybrid"
    assert [item["id"] for item in result["memories"]] == [memory_id]

    with manager.engine.begin() as connection:
        ensure_memory_fts(connection)
        assert connection.execute(text("SELECT count(*) FROM memory_fts")).scalar_one() == 1
