from fastapi import APIRouter, HTTPException
from models import (
    LaTeXCompileRequest,
    LaTeXCompileResponse,
    LaTeXValidateRequest,
    LaTeXValidateResponse,
    ModelsResponse,
    ModelInfo,
)
from services.latex_service import latex_service
from services.llm_service import LLMService, MODEL_CONFIGS, DEFAULT_MODELS
import logging

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/latex", tags=["latex"])


@router.post("/compile", response_model=LaTeXCompileResponse)
async def compile_latex(request: LaTeXCompileRequest):
    """
    Compile LaTeX code to PDF

    Returns base64-encoded PDF on success
    """
    logger.info(f"Compiling LaTeX, code length: {len(request.latex_code)}")

    try:
        # First validate the LaTeX
        is_valid, validation_error = latex_service.validate_latex(request.latex_code)
        if not is_valid:
            return LaTeXCompileResponse(
                success=False,
                pdf_base64=None,
                error=f"Invalid LaTeX: {validation_error}",
            )

        # Compile to PDF
        success, pdf_base64, error = latex_service.latex_to_pdf_base64(
            request.latex_code
        )

        return LaTeXCompileResponse(success=success, pdf_base64=pdf_base64, error=error)

    except Exception as e:
        logger.error(f"LaTeX compilation error: {str(e)}")
        return LaTeXCompileResponse(success=False, pdf_base64=None, error=str(e))


@router.post("/validate", response_model=LaTeXValidateResponse)
async def validate_latex(request: LaTeXValidateRequest):
    """
    Validate LaTeX code structure
    """
    try:
        is_valid, error = latex_service.validate_latex(request.latex_code)
        return LaTeXValidateResponse(is_valid=is_valid, error=error)
    except Exception as e:
        logger.error(f"LaTeX validation error: {str(e)}")
        return LaTeXValidateResponse(is_valid=False, error=str(e))


@router.get("/models/{provider}", response_model=ModelsResponse)
async def get_available_models(provider: str):
    """
    Get available models for a specific LLM provider

    Args:
        provider: LLM provider (google, claude, openai, ollama)
    """
    if provider not in MODEL_CONFIGS and provider != "ollama":
        raise HTTPException(
            status_code=400,
            detail=f"Unknown provider: {provider}. Available providers: google, claude, openai, ollama",
        )

    # Get models based on provider
    if provider == "ollama":
        model_list = LLMService.get_ollama_models()
        if not model_list:
            raise HTTPException(
                status_code=503,
                detail="Ollama is not running or no models are installed. Please start Ollama and install models using 'ollama pull <model>'",
            )
    else:
        model_list = MODEL_CONFIGS[provider]

    models = [
        ModelInfo(id=m["id"], name=m["name"], description=m["description"])
        for m in model_list
    ]

    return ModelsResponse(
        provider=provider, models=models, default_model=DEFAULT_MODELS.get(provider, "")
    )


@router.get("/models")
async def get_all_models():
    """
    Get all available models for all providers
    """
    result = {}
    for provider, models in MODEL_CONFIGS.items():
        if provider == "ollama":
            continue  # Skip static config for ollama
        result[provider] = {
            "models": models,
            "default": DEFAULT_MODELS.get(provider, ""),
        }

    # Add Ollama models dynamically
    try:
        ollama_models = LLMService.get_ollama_models()
        if ollama_models:
            result["ollama"] = {
                "models": ollama_models,
                "default": DEFAULT_MODELS.get("ollama", ""),
            }
    except Exception as e:
        logger.warning(f"Could not fetch Ollama models: {str(e)}")

    return result
