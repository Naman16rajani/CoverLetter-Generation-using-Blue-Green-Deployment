'use client'

import { useState } from 'react'
import { motion } from 'framer-motion'
import { extractCoverLetter } from '@/lib/utils'
import { Copy, Check, FileCode2, Eye, Code } from 'lucide-react'

interface CoverLetterPreviewProps {
  aiOutput: string
}

export default function CoverLetterPreview({ aiOutput }: CoverLetterPreviewProps) {
  const coverLetterText = extractCoverLetter(aiOutput)
  const [copied, setCopied] = useState(false)
  const [viewMode, setViewMode] = useState<'preview' | 'code'>('preview')
  
  if (!coverLetterText) {
    return null
  }

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(coverLetterText)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch (err) {
      console.error('Failed to copy:', err)
    }
  }

  // Check if content is LaTeX
  const isLatex = coverLetterText.includes('\\documentclass') || 
                  coverLetterText.includes('\\begin{') ||
                  coverLetterText.includes('\\end{')

  // Extract plain text content from LaTeX for preview
  const getPlainTextPreview = (latex: string) => {
    // Remove LaTeX preamble
    let text = latex
      .replace(/\\documentclass.*?\n/g, '')
      .replace(/\\usepackage.*?\n/g, '')
      .replace(/\\geometry\{[\s\S]*?\}/g, '')
      .replace(/\\definecolor\{[\s\S]*?\}/g, '')
      .replace(/\\begin\{document\}/g, '')
      .replace(/\\end\{document\}/g, '')
      .replace(/\\begin\{letter\}\{[\s\S]*?\}/g, '')
      .replace(/\\end\{letter\}/g, '')
      .replace(/\\date\{.*?\}/g, '')
      .replace(/\\opening\{(.*?)\}/g, '$1\n\n')
      .replace(/\\closing\{(.*?)\}/g, '\n\n$1')
      .replace(/\\vspace\{.*?\}/g, '')
      .replace(/\\textbf\{(.*?)\}/g, '$1')
      .replace(/\\\\/g, '\n')
      .replace(/\n{3,}/g, '\n\n')
      .trim()
    
    return text
  }

  const previewText = isLatex ? getPlainTextPreview(coverLetterText) : coverLetterText

  return (
    <motion.div
      initial={{ opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.5 }}
      className="bg-white rounded-2xl shadow-xl border border-slate-200 overflow-hidden max-w-4xl mx-auto"
    >
      {/* Header */}
      <div className="bg-gradient-to-r from-violet-50 to-purple-50 px-6 py-4 border-b border-slate-200">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-md">
              <FileCode2 className="w-5 h-5 text-white" />
            </div>
            <div>
              <h2 className="text-lg font-bold text-slate-900">Your Cover Letter</h2>
              <p className="text-xs text-slate-500">
                {isLatex ? 'LaTeX Document' : 'Plain Text'}
              </p>
            </div>
          </div>
          
          <div className="flex items-center gap-2">
            {/* View Toggle */}
            {isLatex && (
              <div className="flex bg-slate-100 rounded-lg p-1">
                <button
                  onClick={() => setViewMode('preview')}
                  className={`flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium transition-all ${
                    viewMode === 'preview'
                      ? 'bg-white text-violet-700 shadow-sm'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  <Eye className="w-3.5 h-3.5" />
                  Preview
                </button>
                <button
                  onClick={() => setViewMode('code')}
                  className={`flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium transition-all ${
                    viewMode === 'code'
                      ? 'bg-white text-violet-700 shadow-sm'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  <Code className="w-3.5 h-3.5" />
                  LaTeX
                </button>
              </div>
            )}
            
            {/* Copy Button */}
            <button
              onClick={handleCopy}
              className={`flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-medium transition-all ${
                copied
                  ? 'bg-green-100 text-green-700'
                  : 'bg-slate-100 hover:bg-slate-200 text-slate-700'
              }`}
            >
              {copied ? (
                <>
                  <Check className="w-4 h-4" />
                  Copied!
                </>
              ) : (
                <>
                  <Copy className="w-4 h-4" />
                  Copy
                </>
              )}
            </button>
          </div>
        </div>
      </div>

      {/* Content */}
      <div className="p-6">
        {viewMode === 'code' && isLatex ? (
          // LaTeX Code View
          <div className="bg-slate-900 rounded-xl p-5 overflow-x-auto">
            <pre className="text-sm font-mono text-slate-300 whitespace-pre-wrap leading-relaxed">
              <code>{coverLetterText}</code>
            </pre>
          </div>
        ) : (
          // Preview View
          <div className="prose prose-slate max-w-none">
            <div className="whitespace-pre-wrap text-slate-800 leading-relaxed">
              {previewText.split('\n').map((paragraph, index) => {
                if (paragraph.trim() === '') return <br key={index} />
                return (
                  <p key={index} className="mb-4 last:mb-0">
                    {paragraph}
                  </p>
                )
              })}
            </div>
          </div>
        )}
      </div>

      {/* Footer hint */}
      {isLatex && (
        <div className="px-6 py-3 bg-slate-50 border-t border-slate-100">
          <p className="text-xs text-slate-500 text-center">
            💡 Tip: Copy the LaTeX code and compile it with Overleaf or any LaTeX editor for a professional PDF
          </p>
        </div>
      )}
    </motion.div>
  )
}
