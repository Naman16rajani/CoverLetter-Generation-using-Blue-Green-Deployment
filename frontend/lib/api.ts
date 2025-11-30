import { LLMProvider, ModelsResponse, AllModelsResponse, LaTeXCompileResponse, ChatResponse, UserResponse } from './types'

const API_URL = process.env.NEXT_PUBLIC_BACKEND_URL || 'http://localhost:8000'

export const api = {
  // Resume endpoints
  async uploadResume(userName: string, fileName: string, fileContent: string) {
    const response = await fetch(`${API_URL}/api/resume/upload`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        user_name: userName,
        file_name: fileName,
        file_content: fileContent,
      }),
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to upload resume')
    }
    
    return response.json()
  },

  async listResumes(userName: string) {
    const response = await fetch(`${API_URL}/api/resume/list/${userName}`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch resumes')
    }
    
    return response.json()
  },

  async getResume(resumeId: string) {
    const response = await fetch(`${API_URL}/api/resume/${resumeId}`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch resume')
    }
    
    return response.json()
  },

  async deleteResume(resumeId: string) {
    const response = await fetch(`${API_URL}/api/resume/${resumeId}`, {
      method: 'DELETE',
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to delete resume')
    }
    
    return response.json()
  },

  // Chat endpoints
  async sendMessage(
    userName: string,
    resumeId: string,
    chatSession: string,
    userMessage: string,
    llmProvider: LLMProvider,
    apiKeys: {
      google?: string
      claude?: string
      openai?: string
      ollama?: string
    },
    latexTemplate?: string,
    llmModel?: string
  ): Promise<ChatResponse> {
    const response = await fetch(`${API_URL}/api/chat/message`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        user_name: userName,
        resume_id: resumeId,
        chat_session: chatSession,
        user_message: userMessage,
        llm_provider: llmProvider,
        llm_model: llmModel,
        api_key_google: apiKeys.google,
        api_key_claude: apiKeys.claude,
        api_key_openai: apiKeys.openai,
        api_key_ollama: apiKeys.ollama,
        latex_template: latexTemplate,
      }),
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to send message')
    }
    
    return response.json()
  },

  async getChatSessions(userName: string, resumeId: string) {
    const response = await fetch(`${API_URL}/api/chat/history/${userName}/${resumeId}`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch chat sessions')
    }
    
    return response.json()
  },

  async getSessionMessages(chatSession: string) {
    const response = await fetch(`${API_URL}/api/chat/session/${chatSession}`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch session messages')
    }
    
    return response.json()
  },

  async deleteChatSession(chatSession: string) {
    const response = await fetch(`${API_URL}/api/chat/session/${chatSession}`, {
      method: 'DELETE',
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to delete chat session')
    }
    
    return response.json()
  },

  // User endpoints
  async updateApiKeys(
    userName: string,
    apiKeys: {
      google?: string
      claude?: string
      openai?: string
      ollama?: string
    }
  ) {
    const response = await fetch(`${API_URL}/api/user/api-keys`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        user_name: userName,
        api_key_google: apiKeys.google,
        api_key_claude: apiKeys.claude,
        api_key_openai: apiKeys.openai,
        api_key_ollama: apiKeys.ollama,
      }),
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to update API keys')
    }
    
    return response.json()
  },

  async removeApiKey(userName: string, provider: LLMProvider) {
    const response = await fetch(`${API_URL}/api/user/api-keys?user_name=${userName}&provider=${provider}`, {
      method: 'DELETE',
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to remove API key')
    }

    return response.json()
  },

  async getUser(userName: string): Promise<UserResponse> {
    const response = await fetch(`${API_URL}/api/user/${userName}`)

    if (!response.ok) {
      throw new Error('Failed to fetch user')
    }

    return response.json()
  },

  // Cover letter template endpoints
  async updateCoverLetterTemplate(userName: string, template: string) {
    const response = await fetch(`${API_URL}/api/user/cover-letter-template`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        user_name: userName,
        cover_letter_template: template,
      }),
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to update cover letter template')
    }

    return response.json()
  },

  async deleteCoverLetterTemplate(userName: string) {
    const response = await fetch(`${API_URL}/api/user/cover-letter-template?user_name=${userName}`, {
      method: 'DELETE',
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to delete cover letter template')
    }

    return response.json()
  },

  // Next.js API routes for LaTeX conversion (no Python backend)
  async convertLatexToPdf(latexCode: string, filename = 'cover_letter'): Promise<Blob> {
    const response = await fetch('/api/latex/to-pdf', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ latexCode, filename }),
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.details || error.error || 'Failed to convert to PDF')
    }

    return response.blob()
  },

  async convertLatexToDocx(latexCode: string, filename = 'cover_letter'): Promise<Blob> {
    const response = await fetch('/api/latex/to-docx', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ latexCode, filename }),
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.details || error.error || 'Failed to convert to DOCX')
    }

    return response.blob()
  },

  async createUser(userName: string, userEmail: string, name: string) {
    const response = await fetch(`${API_URL}/api/user/create?user_name=${userName}&user_email=${userEmail}&name=${name}`, {
      method: 'POST',
    })

    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to create user')
    }

    return response.json()
  },

  // Model selection endpoints
  async getModels(provider: LLMProvider): Promise<ModelsResponse> {
    const response = await fetch(`${API_URL}/api/latex/models/${provider}`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch models')
    }
    
    return response.json()
  },

  async getAllModels(): Promise<AllModelsResponse> {
    const response = await fetch(`${API_URL}/api/latex/models`)
    
    if (!response.ok) {
      throw new Error('Failed to fetch all models')
    }
    
    return response.json()
  },

  // LaTeX compilation endpoints
  async compileLaTeX(latexCode: string): Promise<LaTeXCompileResponse> {
    const response = await fetch(`${API_URL}/api/latex/compile`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ latex_code: latexCode }),
    })
    
    if (!response.ok) {
      const error = await response.json()
      throw new Error(error.detail || 'Failed to compile LaTeX')
    }
    
    return response.json()
  },

  async validateLaTeX(latexCode: string): Promise<{ is_valid: boolean; error?: string }> {
    const response = await fetch(`${API_URL}/api/latex/validate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ latex_code: latexCode }),
    })
    
    if (!response.ok) {
      throw new Error('Failed to validate LaTeX')
    }
    
    return response.json()
  },
}
