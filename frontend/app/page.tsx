'use client'

import { useState, useEffect } from 'react'
import { useRouter } from 'next/navigation'
import { motion } from 'framer-motion'
import { FileText, Upload, LogOut, Key, Plus, Sparkles, Zap, Shield, FileCode, Trash2 } from 'lucide-react'
import ResumeUploader from '@/components/ResumeUploader'
import ApiKeyModal from '@/components/ApiKeyModal'
import ThemeToggle from '@/components/ThemeToggle'
import { api } from '@/lib/api'
import { Resume, LLMProvider } from '@/lib/types'
import { supabase } from '@/lib/supabase'

export default function HomePage() {
  const router = useRouter()
  const [userName, setUserName] = useState('')
  const [resumes, setResumes] = useState<Resume[]>([])
  const [loading, setLoading] = useState(true)
  const [uploading, setUploading] = useState(false)
  const [showApiModal, setShowApiModal] = useState(false)
  const [showUploader, setShowUploader] = useState(false)
  const [apiKeys, setApiKeys] = useState({
    google: false,
    claude: false,
    openai: false,
    ollama: false,
  })

  useEffect(() => {
    checkAuth()
  }, [])

  const checkAuth = async () => {
    const { data: { user } } = await supabase.auth.getUser()
    
    if (!user) {
      router.push('/auth/login')
      return
    }
    
    const username = user.email?.split('@')[0] || user.id
    setUserName(username)
    
    // Check if user exists in database, if not create
    try {
      await api.getUser(username)
    } catch {
      await api.createUser(username, user.email!, user.email!)
    }
    
    loadResumes(username)
    checkApiKeys(username)
  }

  const loadResumes = async (username: string) => {
    setLoading(true)
    try {
      const data = await api.listResumes(username)
      setResumes(data.resumes || [])
    } catch (error) {
      console.error('Error loading resumes:', error)
    } finally {
      setLoading(false)
    }
  }

  const checkApiKeys = async (username: string) => {
    try {
      const userData = await api.getUser(username)
      setApiKeys({
        google: userData.has_google_key,
        claude: userData.has_claude_key,
        openai: userData.has_openai_key,
        ollama: userData.has_ollama_key,
      })
    } catch (error) {
      console.error('Error checking API keys:', error)
    }
  }

  const handleUpload = async (file: File, base64: string) => {
    setUploading(true)
    try {
      const result = await api.uploadResume(userName, file.name, base64)
      loadResumes(userName)
      setShowUploader(false)
    } catch (error) {
      console.error('Error uploading resume:', error)
      alert('Failed to upload resume. Please try again.')
    } finally {
      setUploading(false)
    }
  }

  const handleResumeSelect = (resume: Resume) => {
    if (!apiKeys.google && !apiKeys.claude && !apiKeys.openai) {
      setShowApiModal(true)
      return
    }
    router.push(`/chat?resume_id=${resume.resume_id}`)
  }

  const handleApiKeySave = async (provider: LLMProvider, apiKey: string) => {
    try {
      await api.updateApiKeys(userName, {
        [provider]: apiKey
      })
      checkApiKeys(userName)
    } catch (error) {
      console.error('Error saving API key:', error)
      alert('Failed to save API key. Please try again.')
    }
  }

  const handleRemoveApiKey = async (provider: LLMProvider) => {
    try {
      await api.removeApiKey(userName, provider)
      setApiKeys((prev) => ({
        ...prev,
        [provider]: false
      }))
    } catch (error) {
      console.error('Error removing API key:', error)
      alert('Failed to remove API key. Please try again.')
    }
  }

  const handleLogout = async () => {
    await supabase.auth.signOut()
    router.push('/auth/login')
  }

  const handleDeleteResume = async (e: React.MouseEvent, resumeId: string) => {
    e.stopPropagation()
    
    if (!confirm('Are you sure you want to delete this resume? This will also delete all associated chat history.')) {
      return
    }
    
    try {
      await api.deleteResume(resumeId)
      setResumes(prev => prev.filter(r => r.resume_id !== resumeId))
    } catch (error) {
      console.error('Error deleting resume:', error)
      alert('Failed to delete resume. Please try again.')
    }
  }

  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-50 via-white to-violet-50/30 dark:from-slate-900 dark:via-slate-900 dark:to-slate-800">
      {/* Background Pattern */}
      <div className="fixed inset-0 -z-10">
        <div className="absolute inset-0 bg-[linear-gradient(to_right,#8080800a_1px,transparent_1px),linear-gradient(to_bottom,#8080800a_1px,transparent_1px)] bg-[size:24px_24px]"></div>
        <div className="absolute left-0 right-0 top-0 -z-10 m-auto h-[310px] w-[310px] rounded-full bg-violet-400 opacity-10 blur-[100px]"></div>
        <div className="absolute right-0 top-1/3 -z-10 h-[310px] w-[310px] rounded-full bg-purple-400 opacity-10 blur-[100px]"></div>
      </div>

      {/* Header */}
      <header className="border-b border-slate-200/80 dark:border-slate-700/80 bg-white/80 dark:bg-slate-900/80 backdrop-blur-xl sticky top-0 z-30">
        <div className="max-w-7xl mx-auto px-6 py-4 flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div className="w-11 h-11 rounded-xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-lg shadow-violet-500/25">
              <Sparkles className="w-6 h-6 text-white" />
            </div>
            <div>
              <h1 className="text-xl font-bold text-slate-900 dark:text-white tracking-tight">AI Cover Letter Generator</h1>
              <p className="text-xs text-slate-500 dark:text-slate-400">Welcome back, {userName}</p>
            </div>
          </div>
          
          <div className="flex items-center gap-3">
            <ThemeToggle />
            <button
              onClick={() => setShowApiModal(true)}
              className="flex items-center gap-2 px-4 py-2.5 bg-white dark:bg-slate-800 hover:bg-slate-50 dark:hover:bg-slate-700 border border-slate-200 dark:border-slate-600 rounded-xl transition-all duration-200 shadow-sm"
            >
              <Key className="w-4 h-4 text-slate-600 dark:text-slate-300" />
              <span className="text-sm font-medium text-slate-700 dark:text-slate-200">API Keys</span>
              {(apiKeys.google || apiKeys.claude || apiKeys.openai || apiKeys.ollama) && (
                <span className="relative flex h-2.5 w-2.5">
                  <span className="animate-ping absolute inline-flex h-full w-full rounded-full bg-green-400 opacity-75"></span>
                  <span className="relative inline-flex rounded-full h-2.5 w-2.5 bg-green-500"></span>
                </span>
              )}
            </button>
            <button
              onClick={handleLogout}
              className="flex items-center gap-2 px-4 py-2.5 bg-white dark:bg-slate-800 hover:bg-slate-50 dark:hover:bg-slate-700 border border-slate-200 dark:border-slate-600 rounded-xl transition-all duration-200 shadow-sm"
            >
              <LogOut className="w-4 h-4 text-slate-600 dark:text-slate-300" />
              <span className="text-sm font-medium text-slate-700 dark:text-slate-200">Logout</span>
            </button>
          </div>
        </div>
      </header>

      {/* Main Content */}
      <main className="max-w-7xl mx-auto px-6 py-12">
        {/* Hero Section */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          className="text-center mb-16"
        >
          <div className="inline-flex items-center gap-2 px-4 py-2 bg-violet-100 dark:bg-violet-900/50 text-violet-700 dark:text-violet-300 rounded-full text-sm font-medium mb-6">
            <Zap className="w-4 h-4" />
            Powered by Multi-Agent AI System
          </div>
          <h2 className="text-5xl font-bold text-slate-900 dark:text-white mb-4 tracking-tight">
            Create Your Perfect{' '}
            <span className="bg-gradient-to-r from-violet-600 to-purple-600 bg-clip-text text-transparent">
              Cover Letter
            </span>
          </h2>
          <p className="text-xl text-slate-600 dark:text-slate-300 max-w-2xl mx-auto leading-relaxed">
            Upload your resume and let our intelligent multi-agent system craft a compelling, 
            professionally formatted cover letter in LaTeX
          </p>
          
          {/* Feature Pills */}
          <div className="flex flex-wrap justify-center gap-3 mt-8">
            <div className="flex items-center gap-2 px-4 py-2 bg-white dark:bg-slate-800 rounded-xl border border-slate-200 dark:border-slate-700 shadow-sm">
              <div className="w-8 h-8 rounded-lg bg-violet-100 dark:bg-violet-900/50 flex items-center justify-center">
                <Sparkles className="w-4 h-4 text-violet-600 dark:text-violet-400" />
              </div>
              <span className="text-sm font-medium text-slate-700 dark:text-slate-200">Content Agent</span>
            </div>
            <div className="flex items-center gap-2 px-4 py-2 bg-white dark:bg-slate-800 rounded-xl border border-slate-200 dark:border-slate-700 shadow-sm">
              <div className="w-8 h-8 rounded-lg bg-purple-100 dark:bg-purple-900/50 flex items-center justify-center">
                <FileCode className="w-4 h-4 text-purple-600 dark:text-purple-400" />
              </div>
              <span className="text-sm font-medium text-slate-700 dark:text-slate-200">Formatter Agent</span>
            </div>
            <div className="flex items-center gap-2 px-4 py-2 bg-white dark:bg-slate-800 rounded-xl border border-slate-200 dark:border-slate-700 shadow-sm">
              <div className="w-8 h-8 rounded-lg bg-indigo-100 dark:bg-indigo-900/50 flex items-center justify-center">
                <Shield className="w-4 h-4 text-indigo-600 dark:text-indigo-400" />
              </div>
              <span className="text-sm font-medium text-slate-700 dark:text-slate-200">LaTeX Output</span>
            </div>
          </div>
        </motion.div>

        {/* Upload Section */}
        {showUploader && (
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            className="max-w-2xl mx-auto mb-12"
          >
            <ResumeUploader onUpload={handleUpload} isUploading={uploading} />
            <button
              onClick={() => setShowUploader(false)}
              className="mt-4 text-sm text-slate-500 dark:text-slate-400 hover:text-slate-700 dark:hover:text-slate-200 mx-auto block transition-colors"
            >
              Cancel
            </button>
          </motion.div>
        )}

        {/* Resumes Grid */}
        <div className="max-w-5xl mx-auto">
          {!showUploader && (
            <div className="flex items-center justify-between mb-6">
              <h3 className="text-2xl font-bold text-slate-900 dark:text-white tracking-tight">Your Resumes</h3>
              <button
                onClick={() => setShowUploader(true)}
                className="btn-primary flex items-center gap-2"
              >
                <Plus className="w-5 h-5" />
                <span>Upload New Resume</span>
              </button>
            </div>
          )}

          {loading ? (
            <div className="flex items-center justify-center py-20">
              <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-violet-600"></div>
            </div>
          ) : resumes.length === 0 && !showUploader ? (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              className="text-center py-20"
            >
              <div className="w-20 h-20 rounded-2xl bg-slate-100 dark:bg-slate-800 flex items-center justify-center mx-auto mb-4">
                <Upload className="w-10 h-10 text-slate-400 dark:text-slate-500" />
              </div>
              <h3 className="text-xl font-semibold text-slate-900 dark:text-white mb-2">No resumes yet</h3>
              <p className="text-slate-600 dark:text-slate-400 mb-6">Upload your first resume to get started</p>
              <button
                onClick={() => setShowUploader(true)}
                className="btn-primary"
              >
                Upload Resume
              </button>
            </motion.div>
          ) : !showUploader && (
            <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
              {resumes.map((resume, index) => (
                <motion.div
                  key={resume.resume_id}
                  initial={{ opacity: 0, y: 20 }}
                  animate={{ opacity: 1, y: 0 }}
                  transition={{ delay: index * 0.1 }}
                  className="relative group"
                >
                  <button
                    onClick={() => handleResumeSelect(resume)}
                    className="w-full bg-white dark:bg-slate-800 rounded-2xl p-6 border border-slate-200 dark:border-slate-700 hover:border-violet-200 dark:hover:border-violet-700 hover:shadow-xl hover:shadow-violet-500/10 transition-all duration-300 text-left"
                  >
                    <div className="flex items-start gap-4">
                      <div className="w-12 h-12 rounded-xl bg-gradient-to-r from-violet-100 to-purple-100 dark:from-violet-900/50 dark:to-purple-900/50 flex items-center justify-center group-hover:scale-110 transition-transform">
                        <FileText className="w-6 h-6 text-violet-600 dark:text-violet-400" />
                      </div>
                      <div className="flex-1 min-w-0">
                        <h4 className="font-semibold text-slate-900 dark:text-white mb-1 truncate">
                          {resume.resume_metadata.file_name}
                        </h4>
                        <p className="text-sm text-slate-500 dark:text-slate-400 mb-2">
                          {(resume.resume_metadata.file_size / 1024).toFixed(1)} KB
                        </p>
                        <p className="text-xs text-slate-400 dark:text-slate-500">
                          Uploaded {new Date(resume.created_at).toLocaleDateString()}
                        </p>
                      </div>
                    </div>
                    
                    <div className="mt-4 pt-4 border-t border-slate-100 dark:border-slate-700 flex items-center justify-between">
                      <span className="text-xs text-slate-500 dark:text-slate-400">Click to generate cover letter</span>
                      <div className="w-8 h-8 rounded-lg bg-violet-100 dark:bg-violet-900/50 flex items-center justify-center group-hover:bg-violet-500 transition-colors">
                        <Sparkles className="w-4 h-4 text-violet-600 dark:text-violet-400 group-hover:text-white transition-colors" />
                      </div>
                    </div>
                  </button>
                  
                  {/* Delete Button */}
                  <button
                    onClick={(e) => handleDeleteResume(e, resume.resume_id)}
                    className="absolute -top-2 -right-2 w-8 h-8 bg-red-500 hover:bg-red-600 text-white rounded-full flex items-center justify-center shadow-lg opacity-0 group-hover:opacity-100 transition-opacity z-10"
                    title="Delete resume"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </motion.div>
              ))}
            </div>
          )}
        </div>
      </main>

      {/* API Key Modal */}
      <ApiKeyModal
        isOpen={showApiModal}
        onClose={() => setShowApiModal(false)}
        onSave={handleApiKeySave}
        onRemoveApiKey={handleRemoveApiKey}
        existingKeys={apiKeys}
      />
    </div>
  )
}
