from pathlib import Path

from app.services.storage_paths import relative_upload_key, resolve_upload_file


def test_resolve_upload_file_accepts_a_moved_uploads_tree(tmp_path: Path, monkeypatch):
    root = tmp_path / "uploads"
    photo = root / "xrays" / "clinic" / "visit" / "ray.jpg"
    photo.parent.mkdir(parents=True)
    photo.write_bytes(b"ray")
    monkeypatch.setattr("app.services.storage_paths.settings.UPLOAD_DIR", str(root))

    windows_path = r"D:\clinic\uploads\xrays\clinic\visit\ray.jpg"
    docker_path = "/app/uploads/xrays/clinic/visit/ray.jpg"
    assert resolve_upload_file(windows_path) == photo
    assert resolve_upload_file(docker_path) == photo
    assert resolve_upload_file("xrays/clinic/visit/ray.jpg") == photo
    assert relative_upload_key(photo) == "xrays/clinic/visit/ray.jpg"


def test_resolve_upload_file_leaves_a_missing_image_alone(tmp_path: Path, monkeypatch):
    monkeypatch.setattr("app.services.storage_paths.settings.UPLOAD_DIR", str(tmp_path / "uploads"))
    assert resolve_upload_file("/app/uploads/xrays/missing.jpg") is None
