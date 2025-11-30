'use client'

import { useState } from 'react'
import { motion, AnimatePresence } from 'framer-motion'
import { X, Key, Save, Shield, Trash2 } from 'lucide-react'
import { LLMProvider } from '@/lib/types'

interface ApiKeyModalProps {
  isOpen: boolean
  onClose: () => void
  onSave: (provider: LLMProvider, apiKey: string) => void
  onRemoveApiKey?: (provider: LLMProvider) => void
  currentProvider?: LLMProvider
  existingKeys?: {
    google: boolean
    claude: boolean
    openai: boolean
    ollama: boolean
  }
}

const providerConfig = {
  google: { 
    name: 'Gemini', 
    color: 'from-blue-500 to-cyan-500', 
    bgColor: 'bg-blue-50', 
    borderColor: 'border-blue-200',
    activeBorder: 'border-blue-500',
    textColor: 'text-blue-700',
    description: 'Google Gemini API'
  },
  claude: { 
    name: 'Claude', 
    color: 'from-orange-500 to-amber-500', 
    bgColor: 'bg-orange-50', 
    borderColor: 'border-orange-200',
    activeBorder: 'border-orange-500',
    textColor: 'text-orange-700',
    description: 'Anthropic Claude API'
  },
  openai: { 
    name: 'OpenAI', 
    color: 'from-emerald-500 to-green-500', 
    bgColor: 'bg-emerald-50', 
    borderColor: 'border-emerald-200',
    activeBorder: 'border-emerald-500',
    textColor: 'text-emerald-700',
    description: 'OpenAI GPT API'
  },
  ollama: { 
    name: 'Ollama', 
    color: 'from-purple-500 to-pink-500', 
    bgColor: 'bg-purple-50', 
    borderColor: 'border-purple-200',
    activeBorder: 'border-purple-500',
    textColor: 'text-purple-700',
    description: 'Local Ollama API'
  },
}

export default function ApiKeyModal({ isOpen, onClose, onSave, onRemoveApiKey, currentProvider = 'google', existingKeys }: ApiKeyModalProps) {
  const [provider, setProvider] = useState<LLMProvider>(currentProvider)
  const [apiKey, setApiKey] = useState('')
  const [saving, setSaving] = useState(false)

  const handleSave = async () => {
    if (!apiKey.trim()) return
    
    setSaving(true)
    try {
      await onSave(provider, apiKey)
      setApiKey('')
      onClose()
    } catch (error) {
      console.error('Error saving API key:', error)
    } finally {
      setSaving(false)
    }
  }

  const config = providerConfig[provider]

  return (
    <AnimatePresence>
      {isOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
          {/* Backdrop */}
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            onClick={onClose}
            className="absolute inset-0 bg-slate-900/60 backdrop-blur-sm"
          />

          {/* Modal */}
          <motion.div
            initial={{ opacity: 0, scale: 0.95, y: 20 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.95, y: 20 }}
            className="relative bg-white dark:bg-slate-900 rounded-2xl shadow-2xl max-w-md w-full overflow-hidden z-10"
          >
            {/* Header */}
            <div className="bg-gradient-to-r from-violet-50 to-purple-50 dark:from-violet-900/30 dark:to-purple-900/30 px-6 py-5 border-b border-slate-200 dark:border-slate-700">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-3">
                  <div className="w-12 h-12 rounded-xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-lg shadow-violet-500/25">
                    <Key className="w-6 h-6 text-white" />
                  </div>
                  <div>
                    <h2 className="text-xl font-bold text-slate-900 dark:text-white tracking-tight">AI API Key</h2>
                    <p className="text-sm text-slate-500 dark:text-slate-400">Configure your LLM provider</p>
                  </div>
                </div>
                <button
                  onClick={onClose}
                  className="p-2 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg transition-colors"
                >
                  <X className="w-5 h-5 text-slate-500 dark:text-slate-400" />
                </button>
              </div>
            </div>

            <div className="p-6">
              {/* Provider Selection */}
              <div className="mb-6">
                <label className="block text-sm font-medium text-slate-700 dark:text-slate-200 mb-3">
                  Select Provider
                </label>
                <div className="grid grid-cols-2 gap-3">
                  {(['google', 'claude', 'openai', 'ollama'] as LLMProvider[]).map((p) => {
                    const pConfig = providerConfig[p]
                    const isSelected = provider === p
                    const hasKey = existingKeys?.[p]
                    
                    return (
                      <div key={p} className="relative group">
                        <button
                          type="button"
                          onClick={() => setProvider(p)}
                          className={`
                            w-full relative flex flex-col items-center gap-1.5 p-4 rounded-xl border-2 font-medium text-sm transition-all duration-200
                            ${isSelected
                              ? `${pConfig.bgColor} dark:bg-opacity-20 ${pConfig.activeBorder} ${pConfig.textColor}`
                              : 'border-slate-200 dark:border-slate-600 bg-white dark:bg-slate-800 text-slate-600 dark:text-slate-300 hover:border-slate-300 dark:hover:border-slate-500 hover:bg-slate-50 dark:hover:bg-slate-700'
                            }
                          `}
                        >
                          {hasKey && (
                            <span className="absolute top-2 right-2 flex h-2.5 w-2.5">
                              <span className="animate-ping absolute inline-flex h-full w-full rounded-full bg-green-400 opacity-75"></span>
                              <span className="relative inline-flex rounded-full h-2.5 w-2.5 bg-green-500"></span>
                            </span>
                          )}
                          <span className="font-semibold">{pConfig.name}</span>
                        </button>
                        
                        {/* Delete Button */}
                        {hasKey && onRemoveApiKey && (
                          <button
                            onClick={(e) => {
                              e.stopPropagation()
                              onRemoveApiKey(p)
                            }}
                            className="absolute -top-2 -right-2 w-6 h-6 bg-red-500 hover:bg-red-600 text-white rounded-full flex items-center justify-center shadow-md opacity-0 group-hover:opacity-100 transition-opacity z-10"
                            title={`Remove ${pConfig.name} API key`}
                          >
                            <Trash2 className="w-3 h-3" />
                          </button>
                        )}
                      </div>
                    )
                  })}
                </div>
              </div>

              {/* API Key Input */}
              <div className="mb-6">
                <label htmlFor="apiKey" className="block text-sm font-medium text-slate-700 dark:text-slate-200 mb-2">
                  {config.name} API Key
                </label>
                <input
                  id="apiKey"
                  type="password"
                  value={apiKey}
                  onChange={(e) => setApiKey(e.target.value)}
                  placeholder={`Enter your ${config.name} API key`}
                  className="w-full px-4 py-3 bg-slate-50 dark:bg-slate-800 border border-slate-200 dark:border-slate-600 rounded-xl text-slate-900 dark:text-slate-100 placeholder-slate-400 dark:placeholder-slate-500 focus:ring-2 focus:ring-violet-500 focus:border-transparent outline-none transition-all"
                />
                <div className="flex items-center gap-2 mt-3 text-xs text-slate-500 dark:text-slate-400">
                  <Shield className="w-3.5 h-3.5" />
                  <span>Your API key is stored securely and never shared.</span>
                </div>
              </div>

              {/* Actions */}
              <div className="flex gap-3">
                <button
                  onClick={onClose}
                  className="flex-1 px-6 py-3 bg-slate-100 dark:bg-slate-800 hover:bg-slate-200 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-200 font-semibold rounded-xl transition-all duration-200"
                >
                  Cancel
                </button>
                <button
                  onClick={handleSave}
                  disabled={!apiKey.trim() || saving}
                  className="flex-1 btn-primary disabled:opacity-50 disabled:cursor-not-allowed flex items-center justify-center gap-2"
                >
                  {saving ? (
                    <>
                      <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
                      <span>Saving...</span>
                    </>
                  ) : (
                    <>
                      <Save className="w-5 h-5" />
                      <span>Save Key</span>
                    </>
                  )}
                </button>
              </div>
            </div>
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  )
}
