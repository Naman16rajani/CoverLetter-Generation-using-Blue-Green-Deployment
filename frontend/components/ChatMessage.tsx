'use client'

import { motion } from 'framer-motion'
import { User, Sparkles, AlertCircle } from 'lucide-react'
import { formatDate } from '@/lib/utils'

interface ChatMessageProps {
  isUser: boolean
  content: string
  timestamp?: string
  isError?: boolean
}

export default function ChatMessage({ isUser, content, timestamp, isError = false }: ChatMessageProps) {
  // Process content to handle markdown-like formatting
  const processContent = (text: string) => {
    // Remove cover letter markers for display
    let processed = text
      .replace(/\/coverletter-begins/gi, '')
      .replace(/\/coverletter-ends/gi, '')
      .trim()
    
    return processed
  }

  const displayContent = processContent(content)

  return (
    <motion.div
      initial={{ opacity: 0, y: 10 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.3, ease: 'easeOut' }}
      className={`flex gap-4 ${isUser ? 'flex-row-reverse' : 'flex-row'}`}
    >
      {/* Avatar */}
      <div className={`
        w-11 h-11 rounded-xl flex items-center justify-center flex-shrink-0 shadow-lg
        ${isUser
          ? 'bg-gradient-to-br from-slate-700 to-slate-800'
          : isError
            ? 'bg-gradient-to-br from-red-500 to-red-600'
            : 'bg-gradient-to-br from-violet-500 to-purple-600'
        }
      `}>
        {isUser ? (
          <User className="w-5 h-5 text-white" />
        ) : isError ? (
          <AlertCircle className="w-5 h-5 text-white" />
        ) : (
          <Sparkles className="w-5 h-5 text-white" />
        )}
      </div>

      {/* Message Bubble */}
      <div className={`flex-1 max-w-3xl ${isUser ? 'items-end' : 'items-start'} flex flex-col`}>
        <div className={`
          px-5 py-4 rounded-2xl shadow-sm transition-shadow hover:shadow-md
          ${isUser
            ? 'bg-gradient-to-br from-slate-700 to-slate-800 text-white rounded-tr-sm'
            : isError
              ? 'bg-gradient-to-br from-red-50 to-red-100 dark:from-red-900/50 dark:to-red-800/50 border border-red-200 dark:border-red-800 text-red-800 dark:text-red-200 rounded-tl-sm'
              : 'bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-slate-800 dark:text-slate-200 rounded-tl-sm'
          }
        `}>
          <p className={`text-sm leading-relaxed whitespace-pre-wrap ${!isUser && !isError && 'prose prose-slate dark:prose-invert prose-sm max-w-none'}`}>
            {displayContent}
          </p>
        </div>
        
        {timestamp && (
          <span className={`text-xs mt-2 px-1 ${
            isUser
              ? 'text-slate-400 dark:text-slate-500'
              : isError
                ? 'text-red-500 dark:text-red-400'
                : 'text-slate-500 dark:text-slate-400'
          }`}>
            {formatDate(timestamp)}
          </span>
        )}
      </div>
    </motion.div>
  )
}
