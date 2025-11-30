'use client'

import { Trash2 } from 'lucide-react'
import { LLMProvider } from '@/lib/types'

interface ModelProviderButtonsProps {
  activeProvider: LLMProvider
  apiKeys: Record<LLMProvider, boolean>
  onProviderChange: (provider: LLMProvider) => void
  onRemoveApiKey?: (provider: LLMProvider) => void
  showDeleteButtons?: boolean
}

const providerConfig = {
  google: { name: 'Gemini', color: 'from-blue-500 to-cyan-500', bgColor: 'bg-blue-50 dark:bg-blue-900/30', borderColor: 'border-blue-200 dark:border-blue-700', textColor: 'text-blue-700 dark:text-blue-300' },
  claude: { name: 'Claude', color: 'from-orange-500 to-amber-500', bgColor: 'bg-orange-50 dark:bg-orange-900/30', borderColor: 'border-orange-200 dark:border-orange-700', textColor: 'text-orange-700 dark:text-orange-300' },
  openai: { name: 'OpenAI', color: 'from-emerald-500 to-green-500', bgColor: 'bg-emerald-50 dark:bg-emerald-900/30', borderColor: 'border-emerald-200 dark:border-emerald-700', textColor: 'text-emerald-700 dark:text-emerald-300' },
  ollama: { name: 'Ollama', color: 'from-purple-500 to-pink-500', bgColor: 'bg-purple-50 dark:bg-purple-900/30', borderColor: 'border-purple-200 dark:border-purple-700', textColor: 'text-purple-700 dark:text-purple-300' },
}

export default function ModelProviderButtons({
  activeProvider,
  apiKeys,
  onProviderChange,
  onRemoveApiKey,
  showDeleteButtons = true,
}: ModelProviderButtonsProps) {
  return (
    <div className="flex gap-2 items-center flex-wrap">
      {(['google', 'claude', 'openai', 'ollama'] as LLMProvider[]).map((provider) => {
        const config = providerConfig[provider]
        const isActive = activeProvider === provider
        const hasKey = apiKeys[provider]

        return (
          <div key={provider} className="relative group">
            <button
              onClick={() => hasKey && onProviderChange(provider)}
              disabled={!hasKey}
              className={`
                relative flex items-center gap-2 px-4 py-2.5 rounded-xl text-sm font-semibold transition-all duration-200 border-2
                ${isActive && hasKey
                  ? `${config.bgColor} ${config.borderColor} ${config.textColor} shadow-md`
                  : hasKey
                    ? 'bg-white dark:bg-slate-800 border-slate-200 dark:border-slate-600 text-slate-700 dark:text-slate-200 hover:bg-slate-50 dark:hover:bg-slate-700 hover:border-slate-300 dark:hover:border-slate-500'
                    : 'bg-slate-50 dark:bg-slate-800/50 border-slate-100 dark:border-slate-700 text-slate-400 dark:text-slate-500 cursor-not-allowed opacity-60'
                }
              `}
            >
              {hasKey && (
                <span className="relative flex h-2.5 w-2.5">
                  <span className={`animate-ping absolute inline-flex h-full w-full rounded-full opacity-75 ${isActive ? 'bg-green-400' : 'bg-green-300'}`}></span>
                  <span className={`relative inline-flex rounded-full h-2.5 w-2.5 ${isActive ? 'bg-green-500' : 'bg-green-400'}`}></span>
                </span>
              )}
              <span>{config.name}</span>
            </button>

            {hasKey && showDeleteButtons && onRemoveApiKey && (
              <button
                onClick={(e) => {
                  e.stopPropagation()
                  onRemoveApiKey(provider)
                }}
                className="absolute -top-2 -right-2 w-6 h-6 bg-red-500 hover:bg-red-600 text-white rounded-full flex items-center justify-center shadow-md opacity-0 group-hover:opacity-100 transition-opacity"
                title={`Remove ${config.name} API key`}
              >
                <Trash2 className="w-3 h-3" />
              </button>
            )}
          </div>
        )
      })}
    </div>
  )
}
