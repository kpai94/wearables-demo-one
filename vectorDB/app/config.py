import os
from dotenv import load_dotenv

load_dotenv()

class Config:
    AZURE_OPENAI_API_KEY = os.getenv("AZURE_OPENAI_API_KEY")
    AZURE_OPENAI_ENDPOINT = os.getenv("AZURE_OPENAI_ENDPOINT")
    AZURE_OPENAI_API_VERSION = os.getenv("AZURE_OPENAI_API_VERSION", "2024-02-01")
    
    # Deployment Names (set these in Azure Portal)
    AZURE_OPENAI_CHAT_DEPLOYMENT = os.getenv("AZURE_OPENAI_CHAT_DEPLOYMENT")
    AZURE_OPENAI_EMBEDDING_DEPLOYMENT = os.getenv("AZURE_OPENAI_EMBEDDING_DEPLOYMENT")

    CHROMA_DB_PATH = os.getenv("CHROMA_DB_PATH", "./data/chroma_db")
    COLLECTION_NAME = "apparel_catalog"

    @classmethod
    def validate(cls) -> None:
        missing = []
        for key in (
            "AZURE_OPENAI_API_KEY",
            "AZURE_OPENAI_ENDPOINT",
            "AZURE_OPENAI_API_VERSION",
            "AZURE_OPENAI_CHAT_DEPLOYMENT",
            "AZURE_OPENAI_EMBEDDING_DEPLOYMENT",
        ):
            if not getattr(cls, key, None):
                missing.append(key)

        if missing:
            raise RuntimeError(
                "Missing required environment variables in .env: "
                + ", ".join(missing)
            )

        if not cls.AZURE_OPENAI_ENDPOINT.startswith("https://"):
            raise RuntimeError(
                "AZURE_OPENAI_ENDPOINT must start with https:// (example: "
                "https://<resource-name>.openai.azure.com/)"
            )
