import asyncio
from datetime import UTC, datetime
from pathlib import Path

from sqlalchemy import select, text

from arvuno_core.config import Settings
from arvuno_core.memory.service import MemoryService
from arvuno_core.multimodal.models import (
    MultimodalCaptureSessionCreate,
    MultimodalConsentCreate,
    MultimodalMediaUpload,
)
from arvuno_core.multimodal.service import MultimodalService
from arvuno_core.observations.service import ObservationService
from arvuno_core.persistence.backup import SqliteBackupService
from arvuno_core.persistence.database import DatabaseManager
from arvuno_core.persistence.models import MultimodalMediaAsset
from arvuno_core.persistence.unit_of_work import SqlAlchemyUnitOfWork
from arvuno_core.schemas.memory import MemoryCreateRequest, MemoryRetrievalRequest
from arvuno_core.spatial.service import SpatialService

PNG = b"\x89PNG\r\n\x1a\n" + b"backup drill media"


def isolated_settings(tmp_path: Path) -> Settings:
    return Settings(
        _env_file=None,
        environment="test",
        api_token="test-api-token",
        data_dir=tmp_path / "data",
        log_dir=tmp_path / "logs",
        backup_dir=tmp_path / "backups",
    )


def test_backup_restore_recovers_memory_metadata_and_private_media(
    tmp_path: Path,
) -> None:
    settings = isolated_settings(tmp_path)
    manager = DatabaseManager(settings)
    manager.initialize_database()

    def factory() -> SqlAlchemyUnitOfWork:
        return SqlAlchemyUnitOfWork(manager.session_factory)

    multimodal = MultimodalService(
        factory,
        ObservationService(factory),
        settings,
    )
    asyncio.run(multimodal.initialize_catalog())
    spatial = SpatialService(factory, environment_name="home")
    root_id = asyncio.run(spatial.ensure_root()).id
    room_id = asyncio.run(
        spatial.create_space(
            parent_id=root_id,
            name="Backup Drill Room",
            space_type="room",
        )
    ).id
    with manager.session_factory() as session:
        environment_id = session.execute(text("SELECT id FROM environments LIMIT 1")).scalar_one()

    memory_service = MemoryService(factory)
    memory = asyncio.run(
        memory_service.create_memory(
            MemoryCreateRequest(
                memory_type="semantic",
                title="Backup recovery fact",
                content="Household backup drill fact that must survive restore.",
                keywords=["backup", "recovery"],
                importance=4,
                source_type="user",
                source_id="backup-drill-user-statement",
                user_confirmed=True,
                environment_id=environment_id,
                space_id=room_id,
            )
        )
    )

    capture_session_id = asyncio.run(
        multimodal.create_capture_session(
            MultimodalCaptureSessionCreate(
                environment_id=environment_id,
                space_id=room_id,
                modality="image",
                purpose="user_query",
                requested_by="local_user",
            )
        )
    ).id
    consent_id = asyncio.run(
        multimodal.create_consent(
            MultimodalConsentCreate(
                environment_id=environment_id,
                user_id="local_user",
                consent_type="capture",
                modality="image",
                purpose="user_query",
                processing_locations=["local"],
                space_ids=[room_id],
            )
        )
    ).id
    asset = asyncio.run(
        multimodal.upload_media(
            capture_session_id,
            MultimodalMediaUpload(
                consent_id=consent_id,
                sensitivity="normal",
                client_captured_at=datetime.now(UTC),
                client_time_source="device_clock",
                client_time_uncertainty_ms=50,
            ),
            PNG,
        )
    )
    with manager.session_factory() as session:
        storage_key = session.execute(
            select(MultimodalMediaAsset.storage_key).where(MultimodalMediaAsset.id == asset.id)
        ).scalar_one()
    assert asyncio.run(multimodal.read_media(asset.id)) == PNG

    manager.dispose()
    backup_service = SqliteBackupService(settings)
    backup_path = backup_service.create_backup()
    assert backup_service.inspect_backup(backup_path).media_complete is True

    damage_manager = DatabaseManager(settings)

    def damage_factory() -> SqlAlchemyUnitOfWork:
        return SqlAlchemyUnitOfWork(damage_manager.session_factory)

    assert asyncio.run(MemoryService(damage_factory).delete_memory(memory.id))["deleted"] == "true"
    damage_manager.dispose()
    media_path = settings.resolved_data_dir / "media" / "multimodal" / storage_key
    assert media_path.is_file()
    media_path.write_bytes(b"corrupted private media")

    restored = backup_service.restore_backup_set(backup_path, replace_existing=True)
    assert restored.metadata_restored is True
    assert restored.media_restored_count == 1
    assert restored.media_complete is True
    assert media_path.read_bytes() == PNG

    verify_manager = DatabaseManager(settings)

    def verify_factory() -> SqlAlchemyUnitOfWork:
        return SqlAlchemyUnitOfWork(verify_manager.session_factory)

    retrieval = asyncio.run(
        MemoryService(verify_factory).retrieve(
            MemoryRetrievalRequest(
                question_type="semantic_fact",
                query="backup recovery",
            )
        )
    )
    assert retrieval.retrieval_strategy == "fts5_deterministic_hybrid"
    assert [item.id for item in retrieval.memories] == [memory.id]
    verify_multimodal = MultimodalService(
        verify_factory,
        ObservationService(verify_factory),
        settings,
    )
    assert asyncio.run(verify_multimodal.read_media(asset.id)) == PNG
    verify_manager.dispose()
