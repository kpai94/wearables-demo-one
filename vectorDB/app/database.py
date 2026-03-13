from langchain_openai import AzureOpenAIEmbeddings
from langchain_chroma import Chroma
from .config import Config

class VectorDB:
    def __init__(self):
        Config.validate()
        self.embeddings = AzureOpenAIEmbeddings(
            azure_deployment=Config.AZURE_OPENAI_EMBEDDING_DEPLOYMENT,
            openai_api_key=Config.AZURE_OPENAI_API_KEY,
            azure_endpoint=Config.AZURE_OPENAI_ENDPOINT,
            api_version=Config.AZURE_OPENAI_API_VERSION
        )
        self.vector_store = Chroma(
            collection_name=Config.COLLECTION_NAME,
            embedding_function=self.embeddings,
            persist_directory=Config.CHROMA_DB_PATH
        )

    def search(self, query: str, k: int = 1):
        return self.vector_store.similarity_search(query, k=k)

    def add_documents(self, documents):
        self.vector_store.add_documents(documents)
