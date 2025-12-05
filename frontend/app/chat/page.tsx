'use client'

import { useState, useEffect, useRef, Suspense } from 'react'
import { useRouter, useSearchParams } from 'next/navigation'
import { motion, AnimatePresence } from 'framer-motion'
import { Send, ArrowLeft, Sparkles, Trash2, FileText, Clock, MessageSquare, ChevronRight, ChevronDown, Settings2, RotateCcw, Cpu, Save, Check, Menu } from 'lucide-react'
import ChatMessage from '@/components/ChatMessage'
import LaTeXEditor from '@/components/LaTeXEditor'
import ThemeToggle from '@/components/ThemeToggle'
import ModelProviderButtons from '@/components/ModelProviderButtons'
import HistorySidebar from '@/components/HistorySidebar'
import { api } from '@/lib/api'
import { Resume, ChatMessage as ChatMsg, LLMProvider, ModelInfo, UserResponse } from '@/lib/types'
import { extractCoverLetter, formatDate } from '@/lib/utils'
import { supabase } from '@/lib/supabase'
import { v4 as uuidv4 } from 'uuid'



// Default LaTeX cover letter template
const DEFAULT_LATEX_TEMPLATE = `\\documentclass[11pt,a4paper]{letter}
\\usepackage[utf8]{inputenc}
\\usepackage[T1]{fontenc}
\\usepackage{geometry}
\\usepackage{xcolor}
\\usepackage{hyperref}

\\geometry{
  left=1in,
  right=1in,
  top=1in,
  bottom=1in
}

\\begin{document}

\\begin{letter}{
  \\textbf{Hiring Manager}\\\\
  Company Name\\\\
  Company Address\\\\
  City, State ZIP
}

\\date{\\today}

\\opening{Dear Hiring Manager,}

\\coverletter-body

\\closing{Sincerely,}

\\vspace{2em}
\\textbf{[Your Name]}\\\\
[Your Email]\\\\
[Your Phone]

\\end{letter}
\\end{document}`

interface ChatSession {
  chat_session: string
  created_at: string
  resume_id: string
}

function ChatPageContent() {
  const router = useRouter()
  const searchParams = useSearchParams()
  const resumeId = searchParams.get('resume_id')
  
  const [userName, setUserName] = useState('')
  const [resume, setResume] = useState<Resume | null>(null)
  const [messages, setMessages] = useState<ChatMsg[]>([])
  const [inputMessage, setInputMessage] = useState('')
  const [sending, setSending] = useState(false)
  const [currentSession, setCurrentSession] = useState(uuidv4())
  const [llmProvider, setLlmProvider] = useState<LLMProvider>('google')
  const [selectedModel, setSelectedModel] = useState<string>('')
  const [availableModels, setAvailableModels] = useState<ModelInfo[]>([])
  const [apiKeys, setApiKeys] = useState<any>({})
  const [coverLetterText, setCoverLetterText] = useState<string | null>(null)
  const [pdfBase64, setPdfBase64] = useState<string | null>(null)
  
  // Chat history state
  const [sessions, setSessions] = useState<ChatSession[]>([])
  const [loadingSessions, setLoadingSessions] = useState(false)
  
  // Mobile sidebar state
  const [isSidebarOpen, setIsSidebarOpen] = useState(false)
  
  // Cover letter settings state
  const [showCoverLetterSettings, setShowCoverLetterSettings] = useState(false)
  const [latexTemplate, setLatexTemplate] = useState('')
  const [templateSaving, setTemplateSaving] = useState(false)
  const [templateSaved, setTemplateSaved] = useState(false)
  
  const messagesEndRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    checkAuthAndLoad()
  }, [resumeId])

  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages])

  useEffect(() => {
    if (userName && resume) {
      loadSessions()
    }
  }, [userName, resume])

  // Load models when provider changes
  useEffect(() => {
    if (apiKeys[llmProvider]) {
      loadModels(llmProvider)
    }
  }, [llmProvider, apiKeys])

  const loadModels = async (provider: LLMProvider) => {
    try {
      const response = await api.getModels(provider)
      setAvailableModels(response.models)
      setSelectedModel(response.default_model)
    } catch (error) {
      console.error('Error loading models:', error)
    }
  }

  const checkAuthAndLoad = async () => {
    const { data: { user } } = await supabase.auth.getUser()
    
    if (!user) {
      router.push('/auth/login')
      return
    }
    
    const username = user.email?.split('@')[0] || user.id
    setUserName(username)
    
    if (resumeId) {
      loadResume(resumeId)
      loadUserApiKeys(username)
    }
  }

  const loadResume = async (id: string) => {
    try {
      const data = await api.getResume(id)
      setResume(data)
    } catch (error) {
      console.error('Error loading resume:', error)
      router.push('/')
    }
  }

  const loadUserApiKeys = async (username: string) => {
    try {
      const userData = await api.getUser(username)
      const keys = {
        google: userData.has_google_key,
        claude: userData.has_claude_key,
        openai: userData.has_openai_key,
        ollama: userData.has_ollama_key,
      }
      setApiKeys(keys)

      // Load saved cover letter template from database
      if (userData.cover_letter_template) {
        setLatexTemplate(userData.cover_letter_template)
      }

      // Set default provider to one that has a key
      if (userData.has_google_key) {
        setLlmProvider('google')
      } else if (userData.has_claude_key) {
        setLlmProvider('claude')
      } else if (userData.has_openai_key) {
        setLlmProvider('openai')
      } else if (userData.has_ollama_key) {
        setLlmProvider('ollama')
      }
    } catch (error) {
      console.error('Error loading API keys:', error)
    }
  }

  // Save cover letter template to database
  const saveCoverLetterTemplate = async (template: string) => {
    if (!userName) return
    
    setTemplateSaving(true)
    setTemplateSaved(false)
    
    try {
      await api.updateCoverLetterTemplate(userName, template)
      setTemplateSaved(true)
      setTimeout(() => setTemplateSaved(false), 2000)
    } catch (error) {
      console.error('Error saving cover letter template:', error)
      alert('Failed to save template. Please try again.')
    } finally {
      setTemplateSaving(false)
    }
  }

  // Handle template change with auto-save debounce
  const handleTemplateChange = (value: string) => {
    setLatexTemplate(value)
    setTemplateSaved(false)
  }

  const loadSessions = async () => {
    if (!resume) return
    
    setLoadingSessions(true)
    try {
      const response = await fetch(
        `${process.env.NEXT_PUBLIC_BACKEND_URL}/api/chat/history/${userName}/${resume.resume_id}`
      )
      const data = await response.json()
      const loadedSessions = data.sessions || []
      
      // Check if current session is already in the loaded sessions
      const currentSessionExists = loadedSessions.some(
        (s: ChatSession) => s.chat_session === currentSession
      )
      
      // If current session is not in the list and has no messages, add it
      if (!currentSessionExists && messages.length === 0) {
        const newSession: ChatSession = {
          chat_session: currentSession,
          created_at: new Date().toISOString(),
          resume_id: resume.resume_id,
        }
        setSessions([newSession, ...loadedSessions])
      } else {
        setSessions(loadedSessions)
      }
    } catch (error) {
      console.error('Error loading sessions:', error)
    } finally {
      setLoadingSessions(false)
    }
  }

  const handleRemoveApiKey = async (provider: LLMProvider) => {
    try {
      await api.removeApiKey(userName, provider)
      setApiKeys((prev: any) => ({
        ...prev,
        [provider]: false
      }))
      if (llmProvider === provider) {
        const remaining = Object.entries({...apiKeys, [provider]: false})
          .find(([_, hasKey]) => hasKey)
        if (remaining) setLlmProvider(remaining[0] as LLMProvider)
      }
    } catch (error) {
      console.error('Error removing API key:', error)
      alert('Failed to remove API key. Please try again.')
    }
  }

  const handleSendMessage = async () => {
    if (!inputMessage.trim() || !resumeId || sending) return
    
    const userMessage = inputMessage.trim()
    setInputMessage('')
    setSending(true)
    
    const newUserMsg: ChatMsg = {
      chat_id: uuidv4(),
      user_name: userName,
      resume_id: resumeId,
      user_message: userMessage,
      ai_output: '',
      chat_session: currentSession,
      created_at: new Date().toISOString(),
    }
    setMessages(prev => [...prev, newUserMsg])
    
    try {
      const response = await api.sendMessage(
        userName,
        resumeId,
        currentSession,
        userMessage,
        llmProvider,
        latexTemplate || undefined,
        selectedModel || undefined
      )
      
      const aiMsg: ChatMsg = {
        chat_id: response.chat_id,
        user_name: userName,
        resume_id: resumeId,
        user_message: '',
        ai_output: response.ai_output,
        chat_session: currentSession,
        created_at: new Date().toISOString(),
      }
      setMessages(prev => [...prev, aiMsg])
      
      if (response.has_cover_letter && response.cover_letter_text) {
        setCoverLetterText(response.cover_letter_text)
        if (response.pdf_base64) {
          setPdfBase64(response.pdf_base64)
        }
      }
      
      loadSessions()
    } catch (error: any) {
      console.error('Error sending message:', error)

      // Create an error message in the chat
      const errorMsg: ChatMsg = {
        chat_id: uuidv4(),
        user_name: userName,
        resume_id: resumeId,
        user_message: '',
        ai_output: `❌ An error occurred while processing your message.\n\n**Error Details:** ${error.message || 'Unknown error'}\n\nPlease check your API keys and try again, or contact support if the problem persists.`,
        chat_session: currentSession,
        created_at: new Date().toISOString(),
      }
      setMessages(prev => [...prev, errorMsg])
    } finally {
      setSending(false)
    }
  }

  const handleSessionSelect = async (sessionId: string) => {
    setCurrentSession(sessionId)
    setMessages([])
    setCoverLetterText(null)
    setPdfBase64(null)
    
    try {
      const data = await api.getSessionMessages(sessionId)
      const formattedMessages: ChatMsg[] = []
      
      for (const msg of data.messages) {
        formattedMessages.push({
          ...msg,
          ai_output: '',
        })
        if (msg.ai_output) {
          formattedMessages.push({
            ...msg,
            user_message: '',
          })
          
          const cl = extractCoverLetter(msg.ai_output)
          if (cl) setCoverLetterText(cl)
        }
      }
      
      setMessages(formattedMessages)
    } catch (error: any) {
      console.error('Error loading session:', error)

      // Add an error message to the chat
      const errorMsg: ChatMsg = {
        chat_id: uuidv4(),
        user_name: userName,
        resume_id: resumeId || '',
        user_message: '',
        ai_output: `❌ Failed to load chat session.\n\n**Error Details:** ${error.message || 'Unable to load messages from this session'}\n\nPlease try selecting a different session or contact support if the problem persists.`,
        chat_session: sessionId,
        created_at: new Date().toISOString(),
      }
      setMessages([errorMsg])
    }
  }

  const handleNewSession = () => {
    const newSessionId = uuidv4()
    const newSession: ChatSession = {
      chat_session: newSessionId,
      created_at: new Date().toISOString(),
      resume_id: resumeId || '',
    }
    
    setCurrentSession(newSessionId)
    setMessages([])
    setCoverLetterText(null)
    setPdfBase64(null)
    
    // Add new session to the top of the sessions list immediately
    setSessions(prev => [newSession, ...prev])
  }

  const handleLoadDefaultTemplate = () => {
    setLatexTemplate(DEFAULT_LATEX_TEMPLATE)
  }

  const handleLatexChange = (newCode: string) => {
    setCoverLetterText(newCode)
  }

  const handleDeleteSession = async (e: React.MouseEvent, sessionId: string) => {
    e.stopPropagation()
    
    if (!confirm('Are you sure you want to delete this chat session?')) {
      return
    }
    
    try {
      await api.deleteChatSession(sessionId)
      setSessions(prev => prev.filter(s => s.chat_session !== sessionId))
      
      // If the deleted session was the current one, start a new session
      if (currentSession === sessionId) {
        handleNewSession()
      }
    } catch (error) {
      console.error('Error deleting session:', error)
      alert('Failed to delete chat session. Please try again.')
    }
  }

  return (
    <div className="h-screen flex bg-gradient-to-br from-slate-50 via-white to-slate-100 dark:from-slate-900 dark:via-slate-900 dark:to-slate-800">
      {/* Sidebar - Chat History */}
      <aside className="hidden lg:flex w-80 flex-col bg-white dark:bg-slate-900 border-r border-slate-200 dark:border-slate-700 shadow-sm">
        <div className="p-5 border-b border-slate-200 dark:border-slate-700">
          <div className="flex items-center justify-between mb-4">
            <h2 className="text-lg font-bold text-slate-900 dark:text-white tracking-tight">Chat History</h2>
            <button
              onClick={handleNewSession}
              className="p-2 bg-gradient-to-r from-violet-500 to-purple-600 text-white rounded-lg hover:from-violet-600 hover:to-purple-700 transition-all shadow-md hover:shadow-lg"
              title="New Chat"
            >
              <MessageSquare className="w-4 h-4" />
            </button>
          </div>
          
          {resume && (
            <div className="flex items-center gap-3 p-3 bg-gradient-to-r from-violet-50 to-purple-50 dark:from-violet-900/30 dark:to-purple-900/30 rounded-xl border border-violet-100 dark:border-violet-800">
              <div className="w-10 h-10 rounded-lg bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-md">
                <FileText className="w-5 h-5 text-white" />
              </div>
              <div className="flex-1 min-w-0">
                <p className="text-sm font-semibold text-slate-900 dark:text-white truncate">
                  {resume.resume_metadata.file_name}
                </p>
                <p className="text-xs text-slate-500 dark:text-slate-400">Active Resume</p>
              </div>
            </div>
          )}
        </div>

        <div className="flex-1 overflow-y-auto p-4">
          {loadingSessions ? (
            <div className="flex items-center justify-center py-8">
              <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-violet-600"></div>
            </div>
          ) : sessions.length === 0 ? (
            <div className="text-center py-12">
              <div className="w-16 h-16 rounded-full bg-slate-100 dark:bg-slate-800 flex items-center justify-center mx-auto mb-4">
                <MessageSquare className="w-8 h-8 text-slate-400 dark:text-slate-500" />
              </div>
              <p className="text-sm font-medium text-slate-600 dark:text-slate-400">No chat history yet</p>
              <p className="text-xs text-slate-400 dark:text-slate-500 mt-1">Start a conversation below</p>
            </div>
          ) : (
            <div className="space-y-2">
              {sessions.map((session) => (
                <div key={session.chat_session} className="relative group">
                  <button
                    onClick={() => handleSessionSelect(session.chat_session)}
                    className={`w-full p-4 rounded-xl border transition-all duration-200 text-left ${
                      currentSession === session.chat_session
                        ? 'bg-gradient-to-r from-violet-50 to-purple-50 dark:from-violet-900/30 dark:to-purple-900/30 border-violet-200 dark:border-violet-700 shadow-md'
                        : 'bg-white dark:bg-slate-800 hover:bg-slate-50 dark:hover:bg-slate-700 border-slate-200 dark:border-slate-700 hover:border-slate-300 dark:hover:border-slate-600 hover:shadow-sm'
                    }`}
                  >
                    <div className="flex items-start gap-3">
                      <div className={`w-10 h-10 rounded-lg flex items-center justify-center flex-shrink-0 ${
                        currentSession === session.chat_session
                          ? 'bg-gradient-to-r from-violet-500 to-purple-600'
                          : 'bg-gradient-to-r from-slate-400 to-slate-500'
                      }`}>
                        <MessageSquare className="w-5 h-5 text-white" />
                      </div>
                      <div className="flex-1 min-w-0">
                        <p className={`text-sm font-medium mb-1 ${
                          currentSession === session.chat_session ? 'text-violet-900 dark:text-violet-300' : 'text-slate-700 dark:text-slate-200'
                        }`}>
                          Cover Letter Session
                        </p>
                        <div className="flex items-center gap-1 text-xs text-slate-500 dark:text-slate-400">
                          <Clock className="w-3 h-3" />
                          <span>{formatDate(session.created_at)}</span>
                        </div>
                      </div>
                      <ChevronRight className={`w-4 h-4 transition-transform ${
                        currentSession === session.chat_session ? 'text-violet-500' : 'text-slate-400 dark:text-slate-500 group-hover:translate-x-0.5'
                      }`} />
                    </div>
                  </button>
                  
                  {/* Delete Button */}
                  <button
                    onClick={(e) => handleDeleteSession(e, session.chat_session)}
                    className="absolute -top-2 -right-2 w-6 h-6 bg-red-500 hover:bg-red-600 text-white rounded-full flex items-center justify-center shadow-md opacity-0 group-hover:opacity-100 transition-opacity z-10"
                    title="Delete session"
                  >
                    <Trash2 className="w-3 h-3" />
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      </aside>

      {/* Mobile History Sidebar */}
      <HistorySidebar
        isOpen={isSidebarOpen}
        onClose={() => setIsSidebarOpen(false)}
        userName={userName}
        currentResume={resume || undefined}
        onSessionSelect={handleSessionSelect}
        onNewSession={handleNewSession}
        currentSession={currentSession}
      />

      {/* Main Content */}
      <div className="flex-1 flex flex-col">
        {/* Header */}
        <header className="bg-white dark:bg-slate-900 border-b border-slate-200 dark:border-slate-700 shadow-sm">
          <div className="px-6 py-4 flex items-center justify-between">
            <div className="flex items-center gap-4">
              {/* Mobile menu button */}
              <button
                onClick={() => setIsSidebarOpen(true)}
                className="lg:hidden p-2 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg transition-colors"
              >
                <Menu className="w-5 h-5 text-slate-600 dark:text-slate-300" />
              </button>
              <button
                onClick={() => router.push('/')}
                className="p-2 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg transition-colors"
              >
                <ArrowLeft className="w-5 h-5 text-slate-600 dark:text-slate-300" />
              </button>
              <div className="flex items-center gap-3">
                <div className="w-11 h-11 rounded-xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-lg">
                  <Sparkles className="w-6 h-6 text-white" />
                </div>
                <div>
                  <h1 className="text-lg font-bold text-slate-900 dark:text-white tracking-tight">Cover Letter Assistant</h1>
                  {resume && (
                    <p className="text-xs text-slate-500 dark:text-slate-400">{resume.resume_metadata.file_name}</p>
                  )}
                </div>
              </div>
            </div>
            
            {/* LLM Provider Cards */}
            <div className="flex gap-3 items-center">
              <ModelProviderButtons
                activeProvider={llmProvider}
                apiKeys={apiKeys}
                onProviderChange={setLlmProvider}
                onRemoveApiKey={handleRemoveApiKey}
                showDeleteButtons={true}
              />

              {/* Model Selector */}
              {availableModels.length > 0 && (
                <div className="relative">
                  <select
                    value={selectedModel}
                    onChange={(e) => setSelectedModel(e.target.value)}
                    className="appearance-none pl-9 pr-8 py-2.5 bg-white dark:bg-slate-800 border-2 border-slate-200 dark:border-slate-600 rounded-xl text-sm font-medium text-slate-700 dark:text-slate-200 hover:border-slate-300 dark:hover:border-slate-500 focus:border-violet-500 focus:ring-2 focus:ring-violet-500/20 outline-none transition-all cursor-pointer"
                  >
                    {availableModels.map((model) => (
                      <option key={model.id} value={model.id}>
                        {model.name}
                      </option>
                    ))}
                  </select>
                  <Cpu className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400 dark:text-slate-500 pointer-events-none" />
                  <ChevronDown className="absolute right-2 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400 dark:text-slate-500 pointer-events-none" />
                </div>
              )}
              
              {/* Theme Toggle */}
              <ThemeToggle />
            </div>
          </div>
        </header>

        {/* Cover Letter Settings */}
        <div className="bg-gradient-to-r from-slate-50 to-white dark:from-slate-800 dark:to-slate-900 border-b border-slate-200 dark:border-slate-700">
          <button
            onClick={() => setShowCoverLetterSettings(!showCoverLetterSettings)}
            className="w-full px-6 py-3 flex items-center justify-between hover:bg-slate-100/50 dark:hover:bg-slate-700/50 transition-colors"
          >
            <div className="flex items-center gap-3">
              <Settings2 className="w-5 h-5 text-violet-600 dark:text-violet-400" />
              <span className="text-sm font-semibold text-slate-700 dark:text-slate-200">Cover Letter Settings</span>
              {latexTemplate && (
                <span className="px-2 py-0.5 bg-violet-100 dark:bg-violet-900/50 text-violet-700 dark:text-violet-300 text-xs font-medium rounded-full">
                  Custom Format
                </span>
              )}
            </div>
            <ChevronDown className={`w-5 h-5 text-slate-400 dark:text-slate-500 transition-transform ${showCoverLetterSettings ? 'rotate-180' : ''}`} />
          </button>
          
          <AnimatePresence>
            {showCoverLetterSettings && (
              <motion.div
                initial={{ height: 0, opacity: 0 }}
                animate={{ height: 'auto', opacity: 1 }}
                exit={{ height: 0, opacity: 0 }}
                transition={{ duration: 0.2 }}
                className="overflow-hidden"
              >
                <div className="px-6 pb-5 space-y-4">
                  <div>
                    <div className="flex items-center justify-between mb-2">
                      <label className="text-sm font-medium text-slate-700 dark:text-slate-200">
                        Sample Cover Letter Format (LaTeX)
                      </label>
                      <div className="flex items-center gap-2">
                        <button
                          onClick={handleLoadDefaultTemplate}
                          className="flex items-center gap-2 px-3 py-1.5 bg-violet-100 dark:bg-violet-900/50 hover:bg-violet-200 dark:hover:bg-violet-800/50 text-violet-700 dark:text-violet-300 text-xs font-semibold rounded-lg transition-colors"
                        >
                          <RotateCcw className="w-3.5 h-3.5" />
                          Load Default Format
                        </button>
                        <button
                          onClick={() => saveCoverLetterTemplate(latexTemplate)}
                          disabled={templateSaving || !latexTemplate}
                          className={`flex items-center gap-2 px-3 py-1.5 text-xs font-semibold rounded-lg transition-colors ${
                            templateSaved
                              ? 'bg-green-100 dark:bg-green-900/50 text-green-700 dark:text-green-300'
                              : 'bg-emerald-500 hover:bg-emerald-600 text-white disabled:opacity-50 disabled:cursor-not-allowed'
                          }`}
                        >
                          {templateSaving ? (
                            <>
                              <div className="animate-spin rounded-full h-3.5 w-3.5 border-b-2 border-white"></div>
                              Saving...
                            </>
                          ) : templateSaved ? (
                            <>
                              <Check className="w-3.5 h-3.5" />
                              Saved!
                            </>
                          ) : (
                            <>
                              <Save className="w-3.5 h-3.5" />
                              Save Template
                            </>
                          )}
                        </button>
                      </div>
                    </div>
                    <p className="text-xs text-slate-500 dark:text-slate-400 mb-3">
                      Paste your LaTeX template below. Use <code className="px-1.5 py-0.5 bg-slate-100 dark:bg-slate-700 rounded text-violet-600 dark:text-violet-400 font-mono">\coverletter-body</code> as placeholder for the generated content. 
                      <span className="text-violet-600 dark:text-violet-400 font-medium"> Click "Save Template" to use this format for all your cover letters.</span>
                    </p>
                    <textarea
                      value={latexTemplate}
                      onChange={(e) => handleTemplateChange(e.target.value)}
                      placeholder="Paste your LaTeX cover letter template here, or click 'Load Default Format' to start with a template..."
                      className="w-full h-48 px-4 py-3 bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-600 rounded-xl text-sm font-mono text-slate-800 dark:text-slate-200 placeholder-slate-400 dark:placeholder-slate-500 focus:ring-2 focus:ring-violet-500 focus:border-transparent outline-none transition-all resize-none"
                    />
                  </div>
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        </div>

        {/* Main Chat Area */}
        <div className="flex-1 overflow-y-auto px-6 py-8">
          <div className="max-w-5xl mx-auto space-y-6">
            {messages.length === 0 ? (
              <motion.div
                initial={{ opacity: 0, y: 20 }}
                animate={{ opacity: 1, y: 0 }}
                className="text-center py-20"
              >
                <div className="w-24 h-24 rounded-2xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center mx-auto mb-6 shadow-2xl">
                  <Sparkles className="w-12 h-12 text-white" />
                </div>
                <h2 className="text-2xl font-bold text-slate-900 dark:text-white mb-3 tracking-tight">
                  Let's Create Your Cover Letter
                </h2>
                <p className="text-slate-600 dark:text-slate-300 max-w-md mx-auto leading-relaxed">
                  Tell me about the job you're applying for, and I'll help you craft the perfect cover letter using a multi-agent AI system.
                </p>
                <div className="mt-6 flex flex-wrap justify-center gap-2">
                  <span className="px-3 py-1.5 bg-violet-100 dark:bg-violet-900/50 text-violet-700 dark:text-violet-300 text-xs font-medium rounded-full">Content Agent</span>
                  <span className="px-3 py-1.5 bg-purple-100 dark:bg-purple-900/50 text-purple-700 dark:text-purple-300 text-xs font-medium rounded-full">Formatter Agent</span>
                  <span className="px-3 py-1.5 bg-indigo-100 dark:bg-indigo-900/50 text-indigo-700 dark:text-indigo-300 text-xs font-medium rounded-full">PDF Output</span>
                </div>
              </motion.div>
            ) : (
              <>
                {messages.map((msg, index) => (
                  <div key={index}>
                    {msg.user_message && (
                      <ChatMessage
                        isUser={true}
                        content={msg.user_message}
                        timestamp={msg.created_at}
                      />
                    )}
                    {msg.ai_output && (
                      <ChatMessage
                        isUser={false}
                        content={msg.ai_output}
                        timestamp={msg.created_at}
                        isError={msg.ai_output.includes('❌') && (msg.ai_output.includes('error occurred') || msg.ai_output.includes('Error Details') || msg.ai_output.includes('Failed to'))}
                      />
                    )}
                  </div>
                ))}
                
                {/* LaTeX Editor with PDF Preview */}
                {coverLetterText && (
                  <motion.div 
                    initial={{ opacity: 0, y: 20 }}
                    animate={{ opacity: 1, y: 0 }}
                    className="mt-8"
                  >
                    <LaTeXEditor
                      initialCode={coverLetterText}
                      pdfBase64={pdfBase64 || undefined}
                      onCodeChange={handleLatexChange}
                    />
                  </motion.div>
                )}
              </>
            )}
            <div ref={messagesEndRef} />
          </div>
        </div>

        {/* Input Area */}
        <div className="bg-white dark:bg-slate-900 border-t border-slate-200 dark:border-slate-700 p-6">
          <div className="max-w-5xl mx-auto">
            <div className="flex gap-3">
              <input
                type="text"
                value={inputMessage}
                onChange={(e) => setInputMessage(e.target.value)}
                onKeyPress={(e) => e.key === 'Enter' && handleSendMessage()}
                placeholder="Describe the job position or paste the job description..."
                disabled={sending}
                className="flex-1 px-6 py-4 bg-slate-50 dark:bg-slate-800 border border-slate-200 dark:border-slate-600 rounded-xl focus:ring-2 focus:ring-violet-500 focus:border-transparent outline-none transition-all duration-200 disabled:opacity-50 text-slate-900 dark:text-slate-100 placeholder-slate-400 dark:placeholder-slate-500"
              />
              <button
                onClick={handleSendMessage}
                disabled={!inputMessage.trim() || sending}
                className="px-8 py-4 bg-gradient-to-r from-violet-500 to-purple-600 hover:from-violet-600 hover:to-purple-700 text-white font-semibold rounded-xl shadow-lg hover:shadow-xl transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed flex items-center gap-2"
              >
                {sending ? (
                  <>
                    <div className="animate-spin rounded-full h-5 w-5 border-b-2 border-white"></div>
                    <span>Generating...</span>
                  </>
                ) : (
                  <>
                    <Send className="w-5 h-5" />
                    <span>Send</span>
                  </>
                )}
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  )
}

// Wrap in Suspense to handle useSearchParams
export default function ChatPage() {
  return (
    <Suspense fallback={
      <div className="h-screen flex items-center justify-center bg-gradient-to-br from-slate-50 via-white to-violet-50/30 dark:from-slate-900 dark:via-slate-900 dark:to-slate-800">
        <div className="text-center">
          <div className="w-16 h-16 rounded-2xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center mx-auto mb-4 shadow-2xl">
            <Sparkles className="w-8 h-8 text-white" />
          </div>
          <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-violet-600 mx-auto"></div>
          <p className="mt-4 text-slate-600 dark:text-slate-400">Loading chat...</p>
        </div>
      </div>
    }>
      <ChatPageContent />
    </Suspense>
  )
}
