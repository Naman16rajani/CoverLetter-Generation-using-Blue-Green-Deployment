from typing import Optional, Dict, List
from langchain_google_genai import ChatGoogleGenerativeAI
from langchain_anthropic import ChatAnthropic
from langchain_openai import ChatOpenAI
from langchain_ollama import ChatOllama
from pydantic import SecretStr
import httpx
import logging

logger = logging.getLogger(__name__)
# logging.basicConfig(level=logging.INFO,filename="llm_service.log",filemode='a',format='%(asctime)s - %(name)s - %(levelname)s - %(message)s')
# Model configurations for each provider
MODEL_CONFIGS: Dict[str, List[Dict[str, str]]] = {
    "google": [
        {
            "id": "gemini-flash-latest",
            "name": "Gemini 2.5 Flash",
            "description": "Fast and efficient",
        },
        {
            "id": "gemini-3-pro-preview",
            "name": "Gemini 3.0 Pro Preview",
            "description": "Latest Pro model",
        },
        {
            "id": "gemini-flash-lite-latest",
            "name": "Gemini 2.5 Flash Lite",
            "description": "Lightweight model",
        },
    ],
    "claude": [
        {
            "id": "claude-sonnet-4-20250514",
            "name": "Claude Sonnet 4",
            "description": "Latest Sonnet model",
        },
        {
            "id": "claude-3-5-sonnet-20241022",
            "name": "Claude 3.5 Sonnet",
            "description": "Balanced intelligence",
        },
        {
            "id": "claude-3-5-haiku-20241022",
            "name": "Claude 3.5 Haiku",
            "description": "Fast and efficient",
        },
        {
            "id": "claude-3-opus-20240229",
            "name": "Claude 3 Opus",
            "description": "Most capable",
        },
    ],
    "openai": [
        {"id": "gpt-4o", "name": "GPT-4o", "description": "Most capable GPT-4"},
        {
            "id": "gpt-4o-mini",
            "name": "GPT-4o Mini",
            "description": "Fast and affordable",
        },
        {"id": "gpt-4-turbo", "name": "GPT-4 Turbo", "description": "Enhanced GPT-4"},
        {
            "id": "gpt-3.5-turbo",
            "name": "GPT-3.5 Turbo",
            "description": "Fast and efficient",
        },
    ],
    "ollama": [],  # Models fetched dynamically from Ollama API
}

# Default models for each provider
DEFAULT_MODELS: Dict[str, str] = {
    "google": "gemini-flash-latest",
    "claude": "claude-3-5-sonnet-20241022",
    "openai": "gpt-4o-mini",
    "ollama": "qwen3:8b",
}


class LLMService:
    """Service for managing different LLM providers"""

    @staticmethod
    def get_ollama_models(
        base_url: str = "http://localhost:11434",
    ) -> List[Dict[str, str]]:
        """
        Fetch installed Ollama models from the Ollama API

        Args:
            base_url: Ollama API base URL

        Returns:
            List of model configurations
        """
        try:
            response = httpx.get(f"{base_url}/api/tags", timeout=5.0)
            response.raise_for_status()
            data = response.json()

            models = []
            for model in data.get("models", []):
                model_name = model.get("name", "")
                models.append(
                    {
                        "id": model_name,
                        "name": model_name,
                        "description": f"Size: {model.get('size', 'unknown')}",
                    }
                )

            logger.info(f"Found {len(models)} Ollama models")
            return models
        except httpx.TimeoutException:
            logger.warning("Ollama API timeout - is Ollama running?")
            return []
        except httpx.HTTPError as e:
            logger.warning(f"Failed to fetch Ollama models: {str(e)}")
            return []
        except Exception as e:
            logger.error(f"Unexpected error fetching Ollama models: {str(e)}")
            return []

    @staticmethod
    def get_available_models(provider: str) -> List[Dict[str, str]]:
        """
        Get available models for a provider

        Args:
            provider: LLM provider (google, claude, openai, ollama)

        Returns:
            List of model configurations
        """
        if provider == "ollama":
            return LLMService.get_ollama_models()
        return MODEL_CONFIGS.get(provider, [])

    @staticmethod
    def get_default_model(provider: str) -> str:
        """
        Get default model for a provider

        Args:
            provider: LLM provider

        Returns:
            Default model ID
        """
        return DEFAULT_MODELS.get(provider, "")
    
    @staticmethod
    def get_llm(
        provider: str,
        api_key_google: Optional[str] = None,
        api_key_claude: Optional[str] = None,
        api_key_openai: Optional[str] = None,
        api_key_ollama: Optional[str] = None,
        temperature: float = 0.7,
        model: Optional[str] = None,
    ):
        """
        Get LLM instance based on provider

        Args:
            provider: LLM provider (google, claude, openai, ollama)
            api_key_google: Google Gemini API key
            api_key_claude: Claude API key
            api_key_openai: OpenAI API key
            api_key_ollama: Ollama API key (optional, not required for local Ollama)
            temperature: Model temperature
            model: Specific model ID (optional, uses default if not provided)

        Returns:
            LLM instance
        """
        if provider == "google":
            logger.info("LLMService: Initializing Google Gemini")
            if not api_key_google:
                logger.error("LLMService: Google API key is missing")
                raise ValueError("Google API key is required for Gemini")

            model_id = model or DEFAULT_MODELS["google"]
            logger.info(f"LLMService: Using model {model_id}")

            try:
                llm = ChatGoogleGenerativeAI(
                    model=model_id,
                    google_api_key=api_key_google,
                    temperature=temperature,
                )
                logger.info("LLMService: Google Gemini initialized successfully")
                return llm
            except Exception as e:
                logger.error(
                    f"LLMService: Failed to initialize Google Gemini: {str(e)}"
                )
                raise

        elif provider == "claude":
            logger.info("LLMService: Initializing Claude")
            if not api_key_claude:
                logger.error("LLMService: Claude API key is missing")
                raise ValueError("Claude API key is required")

            model_id = model or DEFAULT_MODELS["claude"]
            logger.info(f"LLMService: Using model {model_id}")

            try:
                llm = ChatAnthropic(
                    model_name=model_id,
                    api_key=SecretStr(api_key_claude),
                    temperature=temperature,
                    timeout=120,
                    max_retries=2,
                    stop=None,
                )
                logger.info("LLMService: Claude initialized successfully")
                return llm
            except Exception as e:
                logger.error(f"LLMService: Failed to initialize Claude: {str(e)}")
                raise

        elif provider == "openai":
            logger.info("LLMService: Initializing OpenAI")
            if not api_key_openai:
                logger.error("LLMService: OpenAI API key is missing")
                raise ValueError("OpenAI API key is required")

            model_id = model or DEFAULT_MODELS["openai"]
            logger.info(f"LLMService: Using model {model_id}")

            try:
                llm = ChatOpenAI(
                    model=model_id,
                    openai_api_key=api_key_openai,
                    temperature=temperature,
                )
                logger.info("LLMService: OpenAI initialized successfully")
                return llm
            except Exception as e:
                logger.error(f"LLMService: Failed to initialize OpenAI: {str(e)}")
                raise

        elif provider == "ollama":
            logger.info("LLMService: Initializing Ollama")

            model_id = model or DEFAULT_MODELS["ollama"]
            logger.info(f"LLMService: Using model {model_id}")

            try:
                llm = ChatOllama(
                    model=model_id,
                    base_url="http://localhost:11434",
                    temperature=temperature,
                )
                logger.info("LLMService: Ollama initialized successfully")
                return llm
            except Exception as e:
                logger.error(f"LLMService: Failed to initialize Ollama: {str(e)}")
                raise

        else:
            logger.error(f"LLMService: Unsupported provider: {provider}")
            raise ValueError(f"Unsupported provider: {provider}")

