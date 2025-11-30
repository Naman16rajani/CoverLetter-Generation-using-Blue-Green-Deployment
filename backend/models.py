from pydantic import BaseModel, Field
from typing import Optional, List
from datetime import datetime
from uuid import UUID


class ResumeUploadRequest(BaseModel):
    """Request model for resume upload"""

    user_name: str
    file_name: str
    file_content: str  # Base64 encoded file content


class ResumeUploadResponse(BaseModel):
    """Response model for resume upload"""

    resume_id: str
    resume_text: str
    message: str


class ChatMessageRequest(BaseModel):
    """Request model for chat message"""

    user_name: str
    resume_id: str
    chat_session: str
    user_message: str
    api_key_google: Optional[str] = None
    api_key_claude: Optional[str] = None
    api_key_openai: Optional[str] = None
    api_key_ollama: Optional[str] = None
    llm_provider: str = "google"  # google, claude, openai, or ollama
    llm_model: Optional[str] = None  # Specific model ID (optional)
    latex_template: Optional[str] = None  # User's preferred LaTeX format


class ChatMessageResponse(BaseModel):
    """Response model for chat message"""

    chat_id: str
    ai_output: str
    has_cover_letter: bool
    cover_letter_text: Optional[str] = None
    pdf_base64: Optional[str] = None  # Base64 encoded PDF


class ChatHistoryResponse(BaseModel):
    """Response model for chat history"""

    chat_id: str
    user_message: str
    ai_output: str
    created_at: datetime


class SessionHistoryResponse(BaseModel):
    """Response model for session history"""

    chat_session: str
    resume_id: str
    messages: List[ChatHistoryResponse]
    created_at: datetime


class ApiKeyUpdateRequest(BaseModel):
    """Request model for API key update"""

    user_name: str
    api_key_google: Optional[str] = None
    api_key_claude: Optional[str] = None
    api_key_openai: Optional[str] = None
    api_key_ollama: Optional[str] = None


class UserResponse(BaseModel):
    """Response model for user info"""

    user_name: str
    user_email: str
    name: str
    has_google_key: bool
    has_claude_key: bool
    has_openai_key: bool
    has_ollama_key: bool
    cover_letter_template: Optional[str] = None


class CoverLetterTemplateRequest(BaseModel):
    """Request model for updating cover letter template"""

    user_name: str
    cover_letter_template: str


class ResumeListResponse(BaseModel):
    """Response model for resume list"""

    resume_id: str
    resume_file_paths: str
    resume_metadata: dict
    created_at: datetime


# New models for PDF compilation and model selection


class ModelInfo(BaseModel):
    """Model information"""

    id: str
    name: str
    description: str


class ModelsResponse(BaseModel):
    """Response model for available models"""

    provider: str
    models: List[ModelInfo]
    default_model: str


class LaTeXCompileRequest(BaseModel):
    """Request model for LaTeX compilation"""

    latex_code: str


class LaTeXCompileResponse(BaseModel):
    """Response model for LaTeX compilation"""

    success: bool
    pdf_base64: Optional[str] = None
    error: Optional[str] = None


class LaTeXValidateRequest(BaseModel):
    """Request model for LaTeX validation"""

    latex_code: str


class LaTeXValidateResponse(BaseModel):
    """Response model for LaTeX validation"""

    is_valid: bool
    error: Optional[str] = None
