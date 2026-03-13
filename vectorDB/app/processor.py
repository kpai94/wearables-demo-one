import base64
import logging
import time
import json
import os
from langchain_openai import AzureChatOpenAI
from langchain_core.messages import HumanMessage
from .config import Config
from .database import VectorDB

logger = logging.getLogger(__name__)

class RAGProcessor:
    def __init__(self):
        Config.validate()
        self.vision_model = AzureChatOpenAI(
            azure_deployment=Config.AZURE_OPENAI_CHAT_DEPLOYMENT,
            openai_api_key=Config.AZURE_OPENAI_API_KEY,
            azure_endpoint=Config.AZURE_OPENAI_ENDPOINT,
            api_version=Config.AZURE_OPENAI_API_VERSION,
            temperature=0,
            max_tokens=160,
        )
        self.offer_speech_llm_enabled = os.getenv("OFFER_SPEECH_LLM", "0") == "1"
        self.offer_speech_model = (
            AzureChatOpenAI(
                azure_deployment=Config.AZURE_OPENAI_CHAT_DEPLOYMENT,
                openai_api_key=Config.AZURE_OPENAI_API_KEY,
                azure_endpoint=Config.AZURE_OPENAI_ENDPOINT,
                api_version=Config.AZURE_OPENAI_API_VERSION,
                temperature=0.3,
                max_tokens=80,
            )
            if self.offer_speech_llm_enabled
            else None
        )
        self.db = VectorDB()

    @staticmethod
    def _extract_offer_percent(offer: str) -> int | None:
        # Simple parse for "5% off" / "10% off" patterns
        import re
        m = re.search(r"(?i)\b(\d{1,2})\s*%\s*off\b", offer or "")
        if not m:
            return None
        try:
            return int(m.group(1))
        except Exception:
            return None

    @staticmethod
    def _default_spoken_offer(*, product_name: str, percent: int, offer_text: str | None) -> str:
        # Short, natural, spoken-friendly.
        if percent >= 10:
            base = f"Good news — there’s {percent} percent off on {product_name}."
        else:
            base = f"Heads up — {percent} percent off on {product_name} right now."
        if offer_text:
            # Keep it short; avoid reading long promo copy verbatim.
            return base + " Want the details?"
        return base + " Want the details?"

    async def _llm_spoken_offer(self, *, product_name: str, percent: int, offer_text: str) -> str | None:
        if not self.offer_speech_model:
            return None
        t0 = time.perf_counter()
        prompt = (
            "Rewrite into ONE friendly sentence that sounds natural when spoken aloud. "
            "Constraints: no emojis, no quotes, <= 140 characters, mention the percent and product name. "
            f"Product: {product_name}\n"
            f"Offer: {percent}% off. Details: {offer_text}"
        )
        try:
            resp = await self.offer_speech_model.ainvoke([HumanMessage(content=prompt)])
            text = (resp.content or "").strip()
            logger.info("offer_speech_llm_ms=%d", int((time.perf_counter() - t0) * 1000))
            return text or None
        except Exception as e:
            logger.info("offer_speech_llm_failed: %s", e)
            return None

    async def _format_top_match(self, top_match, *, reasoning: str):
        product = dict(top_match.metadata or {})
        product["description"] = top_match.page_content

        # Restore complex metadata that was serialized for Chroma.
        offers_json = product.get("offers_json")
        if isinstance(offers_json, str) and "offers" not in product:
            try:
                parsed = json.loads(offers_json)
                if isinstance(parsed, list):
                    product["offers"] = parsed
            except Exception:
                # ignore malformed json
                pass

        response = {
            "success": True,
            "product": product,
            "reasoning": reasoning,
        }

        # Optional: add a spoken-friendly offer line (either templated or LLM-generated).
        offers = product.get("offers") if isinstance(product.get("offers"), list) else None
        if offers:
            for offer in offers:
                if not isinstance(offer, str):
                    continue
                pct = self._extract_offer_percent(offer)
                if pct in (5, 10):
                    spoken = self._default_spoken_offer(product_name=str(product.get("name", "this item")), percent=pct, offer_text=offer)
                    if self.offer_speech_llm_enabled:
                        # Best-effort upgrade to more organic speech.
                        spoken_llm = None
                        try:
                            spoken_llm = await self._llm_spoken_offer(
                                product_name=str(product.get("name", "this item")),
                                percent=pct,
                                offer_text=offer,
                            )
                        except Exception:
                            spoken_llm = None
                        if spoken_llm:
                            spoken = spoken_llm
                    response["spoken_offer"] = spoken
                    break

        return response

    async def process_image_search(self, base64_image: str):
        t0 = time.perf_counter()
        # 1. Analyze image with Vision LLM (keep this cheap/fast)
        vision_prompt = (
            "Describe the main product in this photo for catalog search. "
            "Return 1 short line with: item type, color/pattern, material, key feature/fit, brand if visible."
        )
        
        message = HumanMessage(
            content=[
                {"type": "text", "text": vision_prompt},
                {
                    "type": "image_url",
                    # Hint to use a lower-detail image for speed/cost.
                    "image_url": {"url": f"data:image/jpeg;base64,{base64_image}", "detail": "low"},
                },
            ]
        )
        
        vision_response = await self.vision_model.ainvoke([message])
        query_text = (vision_response.content or "").strip()
        t1 = time.perf_counter()
        
        # 2. Search Vector DB
        results = self.db.search(query_text)
        t2 = time.perf_counter()
        logger.info(
            "search-product timings: vision_ms=%d vectordb_ms=%d query=%r",
            int((t1 - t0) * 1000),
            int((t2 - t1) * 1000),
            query_text[:160],
        )
        
        if not results:
            return {
                "success": False,
                "message": "No matching products found in the catalog.",
                "reasoning": query_text
            }
            
        top_match = results[0]

        return await self._format_top_match(top_match, reasoning=f"Vision analysis: {query_text}")

    async def process_text_search(self, query_text: str, k: int = 1):
        results = self.db.search(query_text, k=k)
        if not results:
            return {
                "success": False,
                "message": "No matching products found in the catalog.",
                "reasoning": query_text,
            }
        return await self._format_top_match(results[0], reasoning=f"Text query: {query_text}")
