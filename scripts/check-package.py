"""Reject non-distribution resources before creating archives."""
from pathlib import Path
import sys

root = Path(sys.argv[1]).resolve(strict=True)
if root.name != "PromptShelf.app":
    raise SystemExit("Expected a PromptShelf.app bundle")
for path in root.rglob("*"):
    if path.is_symlink() and not path.resolve().is_relative_to(root):
        raise SystemExit("Unexpected symlink outside bundle")
    if path.name in {"WorkspaceArchive", "workspace-references.json", ".git", ".env", ".DS_Store"} or \
       path.suffix.lower() in {".sqlite", ".db", ".sqlite3", ".jsonl", ".log", ".pem", ".p12", ".mobileprovision", ".provisionprofile"}:
        raise SystemExit("Unexpected resource: " + str(path.relative_to(root)))
    if path.is_file() and b"/Users/" in path.read_bytes():
        raise SystemExit("Home path found in " + str(path.relative_to(root)))
