'use client'

import { useState, useEffect } from 'react'
import { motion, AnimatePresence } from 'framer-motion'
import { ChevronLeft, MessageSquare, FileText, Clock, Plus, X } from 'lucide-react'
import { formatDate } from '@/lib/utils'
import { Resume } from '@/lib/types'

interface ChatSession {
  chat_session: string
  created_at: string
  resume_id: string
}

interface HistorySidebarProps {
  isOpen: boolean
  onClose: () => void
  userName: string
  currentResume?: Resume
  onSessionSelect: (sessionId: string) => void
  onNewSession?: () => void
  currentSession?: string
}

export default function HistorySidebar({
  isOpen,
  onClose,
  userName,
  currentResume,
  onSessionSelect,
  onNewSession,
  currentSession,
}: HistorySidebarProps) {
  const [sessions, setSessions] = useState<ChatSession[]>([])
  const [loading, setLoading] = useState(false)

  useEffect(() => {
    if (isOpen && currentResume) {
      loadSessions()
    }
  }, [isOpen, currentResume])

  const loadSessions = async () => {
    if (!currentResume) return
    
    setLoading(true)
    try {
      const response = await fetch(
        `${process.env.NEXT_PUBLIC_BACKEND_URL}/api/chat/history/${userName}/${currentResume.resume_id}`
      )
      const data = await response.json()
      setSessions(data.sessions || [])
    } catch (error) {
      console.error('Error loading sessions:', error)
    } finally {
      setLoading(false)
    }
  }

  return (
    <AnimatePresence>
      {isOpen && (
        <>
          {/* Backdrop */}
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            onClick={onClose}
            className="fixed inset-0 bg-slate-900/60 backdrop-blur-sm z-40"
          />

          {/* Sidebar */}
          <motion.div
            initial={{ x: -320 }}
            animate={{ x: 0 }}
            exit={{ x: -320 }}
            transition={{ type: 'spring', damping: 25, stiffness: 200 }}
            className="fixed left-0 top-0 h-full w-80 bg-white shadow-2xl z-50 flex flex-col"
          >
            {/* Header */}
            <div className="p-5 border-b border-slate-200 bg-gradient-to-r from-violet-50 to-purple-50">
              <div className="flex items-center justify-between mb-4">
                <h2 className="text-xl font-bold text-slate-900 tracking-tight">Chat History</h2>
                <button
                  onClick={onClose}
                  className="p-2 hover:bg-slate-100 rounded-lg transition-colors"
                >
                  <X className="w-5 h-5 text-slate-500" />
                </button>
              </div>
              
              {currentResume && (
                <div className="flex items-center gap-3 p-3 bg-white rounded-xl border border-violet-100 shadow-sm">
                  <div className="w-10 h-10 rounded-lg bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-md">
                    <FileText className="w-5 h-5 text-white" />
                  </div>
                  <div className="flex-1 min-w-0">
                    <p className="text-sm font-semibold text-slate-900 truncate">
                      {currentResume.resume_metadata.file_name}
                    </p>
                    <p className="text-xs text-slate-500">Active Resume</p>
                  </div>
                </div>
              )}
              
              {onNewSession && (
                <button
                  onClick={() => {
                    onNewSession()
                    onClose()
                  }}
                  className="w-full mt-4 flex items-center justify-center gap-2 px-4 py-3 bg-gradient-to-r from-violet-500 to-purple-600 text-white rounded-xl font-semibold hover:from-violet-600 hover:to-purple-700 transition-all shadow-lg shadow-violet-500/25"
                >
                  <Plus className="w-5 h-5" />
                  New Chat Session
                </button>
              )}
            </div>

            {/* Sessions List */}
            <div className="flex-1 overflow-y-auto p-4">
              {loading ? (
                <div className="flex items-center justify-center py-8">
                  <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-violet-600"></div>
                </div>
              ) : sessions.length === 0 ? (
                <div className="text-center py-12">
                  <div className="w-16 h-16 rounded-full bg-slate-100 flex items-center justify-center mx-auto mb-4">
                    <MessageSquare className="w-8 h-8 text-slate-400" />
                  </div>
                  <p className="text-sm font-medium text-slate-600">No chat history yet</p>
                  <p className="text-xs text-slate-400 mt-1">
                    Start a conversation to see it here
                  </p>
                </div>
              ) : (
                <div className="space-y-2">
                  {sessions.map((session) => (
                    <button
                      key={session.chat_session}
                      onClick={() => {
                        onSessionSelect(session.chat_session)
                        onClose()
                      }}
                      className={`w-full p-4 rounded-xl border transition-all duration-200 group text-left ${
                        currentSession === session.chat_session
                          ? 'bg-gradient-to-r from-violet-50 to-purple-50 border-violet-200 shadow-md'
                          : 'bg-white hover:bg-slate-50 border-slate-200 hover:border-slate-300 hover:shadow-sm'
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
                            currentSession === session.chat_session ? 'text-violet-900' : 'text-slate-700'
                          }`}>
                            Cover Letter Session
                          </p>
                          <div className="flex items-center gap-1 text-xs text-slate-500">
                            <Clock className="w-3 h-3" />
                            <span>{formatDate(session.created_at)}</span>
                          </div>
                        </div>
                      </div>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </motion.div>
        </>
      )}
    </AnimatePresence>
  )
}
