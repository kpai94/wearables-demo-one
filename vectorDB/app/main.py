import os
import secrets
import logging
from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel
from fastapi.middleware.cors import CORSMiddleware
from .processor import RAGProcessor
import uvicorn

app = FastAPI(title="Apparel RAG Service")
processor = RAGProcessor()

RAG_API_KEY = os.getenv("RAG_API_KEY", "").strip()
logger = logging.getLogger(__name__)

@app.on_event("startup")
async def _startup_seed_if_requested() -> None:
    """
    Optional seeding for deployments where remote exec isn't available/reliable.
    Usage (one-time):
      SEED_ON_STARTUP=1 RESET_DB=1
    """
    if os.getenv("SEED_ON_STARTUP", "0") != "1":
        return
    try:
        logger.info("SEED_ON_STARTUP=1 -> seeding catalog (RESET_DB=%s)", os.getenv("RESET_DB", "0"))
        from scripts.seed import seed_data  # local module in container image
        seed_data()
        logger.info("Seed completed successfully.")
    except Exception as e:
        logger.exception("Seed failed during startup: %s", e)

def _require_api_key(
    authorization: str | None = Header(default=None),
    x_api_key: str | None = Header(default=None),
) -> None:
    """
    Minimal POC auth:
    - If RAG_API_KEY is set in the server environment, require either:
      - Authorization: Bearer <key>
      - x-api-key: <key>
    - If RAG_API_KEY is not set, allow requests (local dev convenience).
    """
    if not RAG_API_KEY:
        return

    candidate: str | None = None
    if authorization:
        parts = authorization.split(" ", 1)
        if len(parts) == 2 and parts[0].lower() == "bearer":
            candidate = parts[1].strip()
    if not candidate and x_api_key:
        candidate = x_api_key.strip()

    if not candidate or not secrets.compare_digest(candidate, RAG_API_KEY):
        raise HTTPException(status_code=401, detail="Unauthorized")

# POC-friendly CORS (lets iOS simulator/device call the API).
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

class ImageRequest(BaseModel):
    image_base64: str

class TextRequest(BaseModel):
    query: str
    k: int = 1

@app.get("/health")
async def health():
    return {"status": "healthy"}

@app.post("/search-product")
async def search_product(request: ImageRequest, _: None = Depends(_require_api_key)):
    try:
        result = await processor.process_image_search(request.image_base64)
        return result
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/search-text")
async def search_text(request: TextRequest, _: None = Depends(_require_api_key)):
    try:
        result = await processor.process_text_search(request.query, k=request.k)
        return result
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8000)
