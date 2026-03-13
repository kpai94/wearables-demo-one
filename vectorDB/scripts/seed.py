from langchain_core.documents import Document
from app.database import VectorDB
from app.config import Config
import os
import shutil
import json
from pathlib import Path

def _sanitize_metadata_for_chroma(metadata: dict) -> dict:
    """
    Chroma metadata values must be str/int/float/bool/None (no lists/dicts).
    Convert complex values into JSON strings under <key>_json.
    """
    safe: dict = {}
    for k, v in (metadata or {}).items():
        if isinstance(v, (str, int, float, bool)) or v is None:
            safe[k] = v
        elif isinstance(v, (list, dict)):
            safe[f"{k}_json"] = json.dumps(v, ensure_ascii=False)
        else:
            # Fallback: stringify unknown types
            safe[k] = str(v)
    return safe

def load_catalog_documents(catalog_dir: Path) -> list[Document]:
    docs: list[Document] = []
    if not catalog_dir.exists():
        raise RuntimeError(f"Catalog directory not found: {catalog_dir}")

    for path in sorted(catalog_dir.glob("*.json")):
        with path.open("r", encoding="utf-8") as f:
            payload = json.load(f)

        page_content = payload.get("page_content")
        metadata = payload.get("metadata", {})
        if not isinstance(page_content, str) or not page_content.strip():
            raise RuntimeError(f"Invalid or missing page_content in {path}")
        if not isinstance(metadata, dict):
            raise RuntimeError(f"Invalid metadata (must be object) in {path}")

        # Helpful default: derive a stable id if caller didn't provide one
        if isinstance(metadata, dict):
            metadata.setdefault("source_file", path.name)

        # Chroma metadata can't store lists/dicts (e.g., offers: [...]).
        safe_metadata = _sanitize_metadata_for_chroma(metadata)

        docs.append(Document(page_content=page_content, metadata=safe_metadata))

    if not docs:
        raise RuntimeError(f"No *.json documents found in catalog directory: {catalog_dir}")

    return docs

def seed_data():
    print("Seeding catalog data into ChromaDB...")

    # Optional: wipe the local Chroma persistence directory for clean re-seeds
    # Usage: RESET_DB=1 uv run python -m scripts.seed
    if os.getenv("RESET_DB", "0") == "1":
        chroma_path = Config.CHROMA_DB_PATH
        if os.path.exists(chroma_path):
            print(f"RESET_DB=1 -> removing existing Chroma DB at: {chroma_path}")
            shutil.rmtree(chroma_path, ignore_errors=True)

    root_dir = Path(__file__).resolve().parents[1]  # .../vectorDB
    catalog_dir = Path(os.getenv("CATALOG_DIR", str(root_dir / "data" / "catalog")))
    print(f"Loading catalog documents from: {catalog_dir}")

    db = VectorDB()
    documents = load_catalog_documents(catalog_dir)
    
    try:
        db.add_documents(documents)
        print(f"Successfully seeded {len(documents)} documents.")
    except Exception as e:
        # Azure OpenAI commonly returns DeploymentNotFound when the deployment name is wrong
        # or the endpoint points to a different resource.
        print("\nERROR: Failed to seed ChromaDB.\n")
        print(f"Reason: {type(e).__name__}: {e}\n")
        print("Troubleshooting tips:")
        print("- Verify AZURE_OPENAI_ENDPOINT points to the same Azure OpenAI resource that has your deployments.")
        print("- Verify AZURE_OPENAI_EMBEDDING_DEPLOYMENT exactly matches your *embedding* deployment name in Azure.")
        print("- If you just created the deployment, wait ~5 minutes and retry.")
        raise

if __name__ == "__main__":
    seed_data()
