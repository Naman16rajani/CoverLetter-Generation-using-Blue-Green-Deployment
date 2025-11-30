export interface User {
  user_name: string
  user_email: string
  name: string
  api_key_google?: string
  api_key_claude?: string
  api_key_openai?: string
  api_key_ollama?: string
  cover_letter_template?: string
}

export interface UserResponse {
  user_name: string
  user_email: string
  name: string
  has_google_key: boolean
  has_claude_key: boolean
  has_openai_key: boolean
  has_ollama_key: boolean
  cover_letter_template?: string
}

export interface Resume {
  resume_id: string
  user_name: string
  resume_text: string
  resume_file_paths: string
  resume_metadata: {
    file_name: string
    file_size: number
    file_type: string
    uploaded_at: string
  }
  created_at: string
}

export interface ChatMessage {
  chat_id: string
  user_name: string
  resume_id: string
  user_message: string
  ai_output: string
  chat_session: string
  created_at: string
}

export interface ChatSession {
  chat_session: string
  resume_id: string
  created_at: string
  messages: ChatMessage[]
}

export interface CoverLetter {
  text: string
  formattedText: string
}

export type LLMProvider = 'google' | 'claude' | 'openai' | 'ollama'

// Model selection types
export interface ModelInfo {
  id: string
  name: string
  description: string
}

export interface ModelsResponse {
  provider: string
  models: ModelInfo[]
  default_model: string
}

export interface AllModelsResponse {
  [provider: string]: {
    models: ModelInfo[]
    default: string
  }
}

// LaTeX compilation types
export interface LaTeXCompileResponse {
  success: boolean
  pdf_base64?: string
  error?: string
}

// Chat response with PDF
export interface ChatResponse {
  chat_id: string
  ai_output: string
  has_cover_letter: boolean
  cover_letter_text?: string
  pdf_base64?: string
}
