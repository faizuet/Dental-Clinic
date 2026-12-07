"""Resolve clinic images when the uploads folder moves between computers."""

from __future__ import annotations

from pathlib import Path

from sqlalchemy import select

from app.core.config import settings
from app.db.session import SessionLocal
from app.models import TreatmentAttachment, User


def upload_root() -> Path:
    return Path(settings.UPLOAD_DIR)


def resolve_upload_file(stored: str | None) -> Path | None:
    if not stored or not str(stored).strip():
        return None
    root = upload_root()
    normalized = str(stored).replace("\\", "/")
    candidates: list[Path] = []
    raw = Path(stored)
    if raw.is_absolute():
        candidates.append(raw)
    else:
        candidates.append(root / stored)
    marker = "/uploads/"
    if marker in normalized:
        candidates.append(root / normalized.split(marker, 1)[1])
    seen: set[Path] = set()
    for candidate in candidates:
        if candidate in seen:
            continue
        seen.add(candidate)
        if candidate.is_file():
            return candidate
    return None


def relative_upload_key(path: Path) -> str | None:
    try:
        return path.resolve().relative_to(upload_root().resolve()).as_posix()
    except (OSError, ValueError):
        return None


def stored_upload_value(path: Path) -> str:
    relative = relative_upload_key(path)
    if relative:
        return relative
    return str(path)


async def remap_stored_files() -> int:
    """Point saved image rows at the current uploads folder when the file is already there."""
    changed = 0
    async with SessionLocal() as session:
        attachments = (await session.execute(select(TreatmentAttachment))).scalars().all()
        for item in attachments:
            resolved = resolve_upload_file(item.stored_path)
            relative = relative_upload_key(resolved) if resolved is not None else None
            if relative and relative != item.stored_path:
                item.stored_path = relative
                changed += 1
        users = (await session.execute(select(User).where(User.avatar_path.is_not(None)))).scalars().all()
        for user in users:
            resolved = resolve_upload_file(user.avatar_path)
            relative = relative_upload_key(resolved) if resolved is not None else None
            if relative and relative != user.avatar_path:
                user.avatar_path = relative
                changed += 1
        if changed:
            await session.commit()
    return changed
