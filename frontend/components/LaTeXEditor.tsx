'use client'

import { useState, useEffect, useCallback } from 'react'
import { motion } from 'framer-motion'
import { FileCode, RefreshCw, Download, AlertCircle, CheckCircle, Eye, Code, Edit3, FileText } from 'lucide-react'
import { api } from '@/lib/api'

interface LaTeXEditorProps {
  initialCode: string
  pdfBase64?: string
  onCodeChange?: (code: string) => void
}

export default function LaTeXEditor({ initialCode, pdfBase64: initialPdf, onCodeChange }: LaTeXEditorProps) {
  const [code, setCode] = useState(initialCode)
  const [pdfBase64, setPdfBase64] = useState(initialPdf)
  const [pdfBlobUrl, setPdfBlobUrl] = useState<string | null>(null)
  const [isCompiling, setIsCompiling] = useState(false)
  const [isDownloadingPdf, setIsDownloadingPdf] = useState(false)
  const [isDownloadingDocx, setIsDownloadingDocx] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [isValid, setIsValid] = useState(true)
  const [viewMode, setViewMode] = useState<'pdf' | 'code' | 'split'>('pdf')
  const [isEditing, setIsEditing] = useState(false)

  // Update code when initialCode changes
  useEffect(() => {
    setCode(initialCode)
  }, [initialCode])

  // Update PDF when initialPdf changes
  useEffect(() => {
    if (initialPdf) {
      setPdfBase64(initialPdf)
    }
  }, [initialPdf])

  // Debounced validation
  useEffect(() => {
    const timer = setTimeout(async () => {
      if (code.trim()) {
        try {
          const result = await api.validateLaTeX(code)
          setIsValid(result.is_valid)
          if (!result.is_valid) {
            setError(result.error || 'Invalid LaTeX')
          } else {
            setError(null)
          }
        } catch (err) {
          // Ignore validation errors during typing
        }
      }
    }, 500)

    return () => clearTimeout(timer)
  }, [code])

  const handleCompile = useCallback(async () => {
    if (!code.trim()) return

    setIsCompiling(true)
    setError(null)

    try {
      const result = await api.compileLaTeX(code)
      if (result.success && result.pdf_base64) {
        setPdfBase64(result.pdf_base64)
        setError(null)
      } else {
        setError(result.error || 'Failed to compile LaTeX')
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to compile LaTeX')
    } finally {
      setIsCompiling(false)
    }
  }, [code])

  const handleCodeChange = (newCode: string) => {
    setCode(newCode)
    onCodeChange?.(newCode)
  }

  // Download PDF using Next.js API route (pandoc conversion)
  const handleDownloadPDF = async () => {
    if (!code) return
    
    setIsDownloadingPdf(true)
    setError(null)
    
    try {
      const blob = await api.convertLatexToPdf(code, 'cover_letter')
      const url = window.URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = 'cover_letter.pdf'
      link.click()
      window.URL.revokeObjectURL(url)
    } catch (err) {
      console.error('PDF download error:', err)
      setError(err instanceof Error ? err.message : 'Failed to generate PDF')
      
      // Fallback: if base64 PDF is available, use that
      if (pdfBase64) {
        const link = document.createElement('a')
        link.href = `data:application/pdf;base64,${pdfBase64}`
        link.download = 'cover_letter.pdf'
        link.click()
      }
    } finally {
      setIsDownloadingPdf(false)
    }
  }

  // Download DOCX using Next.js API route (pandoc conversion)
  const handleDownloadDOCX = async () => {
    if (!code) return
    
    setIsDownloadingDocx(true)
    setError(null)
    
    try {
      const blob = await api.convertLatexToDocx(code, 'cover_letter')
      const url = window.URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = 'cover_letter.docx'
      link.click()
      window.URL.revokeObjectURL(url)
    } catch (err) {
      console.error('DOCX download error:', err)
      setError(err instanceof Error ? err.message : 'Failed to generate DOCX')
    } finally {
      setIsDownloadingDocx(false)
    }
  }

  const handleDownloadTeX = () => {
    const blob = new Blob([code], { type: 'text/x-latex' })
    const url = window.URL.createObjectURL(blob)
    const link = document.createElement('a')
    link.href = url
    link.download = 'cover_letter.tex'
    link.click()
    window.URL.revokeObjectURL(url)
  }

  return (
    <motion.div
      initial={{ opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      className="bg-white rounded-2xl shadow-xl border border-slate-200 overflow-hidden"
    >
      {/* Header */}
      <div className="bg-gradient-to-r from-violet-50 to-purple-50 px-6 py-4 border-b border-slate-200">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-r from-violet-500 to-purple-600 flex items-center justify-center shadow-md">
              <FileCode className="w-5 h-5 text-white" />
            </div>
            <div>
              <h2 className="text-lg font-bold text-slate-900">Cover Letter</h2>
              <div className="flex items-center gap-2">
                {isValid ? (
                  <span className="flex items-center gap-1 text-xs text-green-600">
                    <CheckCircle className="w-3 h-3" />
                    Valid LaTeX
                  </span>
                ) : (
                  <span className="flex items-center gap-1 text-xs text-amber-600">
                    <AlertCircle className="w-3 h-3" />
                    Check syntax
                  </span>
                )}
              </div>
            </div>
          </div>

          <div className="flex items-center gap-2">
            {/* View Mode Toggle */}
            <div className="flex bg-slate-100 rounded-lg p-1">
              <button
                onClick={() => setViewMode('pdf')}
                className={`flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium transition-all ${
                  viewMode === 'pdf'
                    ? 'bg-white text-violet-700 shadow-sm'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                <Eye className="w-3.5 h-3.5" />
                PDF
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
              <button
                onClick={() => setViewMode('split')}
                className={`flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-medium transition-all ${
                  viewMode === 'split'
                    ? 'bg-white text-violet-700 shadow-sm'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                Split
              </button>
            </div>

            {/* Compile Button */}
            <button
              onClick={handleCompile}
              disabled={isCompiling || !isValid}
              className="flex items-center gap-2 px-4 py-2 bg-violet-600 hover:bg-violet-700 text-white rounded-lg text-sm font-medium transition-all disabled:opacity-50 disabled:cursor-not-allowed"
            >
              <RefreshCw className={`w-4 h-4 ${isCompiling ? 'animate-spin' : ''}`} />
              {isCompiling ? 'Compiling...' : 'Recompile'}
            </button>

            {/* Download Buttons */}
            <button
              onClick={handleDownloadPDF}
              disabled={isDownloadingPdf || !code}
              className="flex items-center gap-2 px-4 py-2 bg-rose-600 hover:bg-rose-700 text-white rounded-lg text-sm font-medium transition-all disabled:opacity-50 disabled:cursor-not-allowed"
            >
              {isDownloadingPdf ? (
                <>
                  <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
                  <span>Converting...</span>
                </>
              ) : (
                <>
                  <Download className="w-4 h-4" />
                  PDF
                </>
              )}
            </button>
            <button
              onClick={handleDownloadDOCX}
              disabled={isDownloadingDocx || !code}
              className="flex items-center gap-2 px-4 py-2 bg-blue-600 hover:bg-blue-700 text-white rounded-lg text-sm font-medium transition-all disabled:opacity-50 disabled:cursor-not-allowed"
            >
              {isDownloadingDocx ? (
                <>
                  <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
                  <span>Converting...</span>
                </>
              ) : (
                <>
                  <FileText className="w-4 h-4" />
                  DOCX
                </>
              )}
            </button>
            <button
              onClick={handleDownloadTeX}
              className="flex items-center gap-2 px-4 py-2 bg-slate-600 hover:bg-slate-700 text-white rounded-lg text-sm font-medium transition-all"
            >
              <Download className="w-4 h-4" />
              .tex
            </button>
          </div>
        </div>
      </div>

      {/* Error Message */}
      {error && (
        <div className="px-6 py-3 bg-red-50 border-b border-red-100">
          <div className="flex items-center gap-2 text-red-700 text-sm">
            <AlertCircle className="w-4 h-4" />
            <span>{error}</span>
          </div>
        </div>
      )}

      {/* Content */}
      <div className={`${viewMode === 'split' ? 'flex' : ''}`}>
        {/* PDF Preview */}
        {(viewMode === 'pdf' || viewMode === 'split') && (
          <div className={`${viewMode === 'split' ? 'w-1/2 border-r border-slate-200' : 'w-full'}`}>
            {pdfBase64 ? (
              <iframe
                src={`data:application/pdf;base64,${pdfBase64}`}
                className="w-full h-[600px]"
                title="PDF Preview"
              />
            ) : (
              <div className="h-[600px] flex items-center justify-center bg-slate-50">
                <div className="text-center">
                  <FileCode className="w-16 h-16 text-slate-300 mx-auto mb-4" />
                  <p className="text-slate-500">PDF preview will appear here</p>
                  <p className="text-sm text-slate-400 mt-1">Click "Recompile" to generate PDF</p>
                </div>
              </div>
            )}
          </div>
        )}

        {/* Code Editor */}
        {(viewMode === 'code' || viewMode === 'split') && (
          <div className={`${viewMode === 'split' ? 'w-1/2' : 'w-full'} relative`}>
            <div className="absolute top-3 right-3 z-10">
              <button
                onClick={() => setIsEditing(!isEditing)}
                className={`flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-medium transition-all ${
                  isEditing
                    ? 'bg-violet-100 text-violet-700'
                    : 'bg-slate-100 text-slate-600 hover:bg-slate-200'
                }`}
              >
                <Edit3 className="w-3.5 h-3.5" />
                {isEditing ? 'Editing' : 'Edit'}
              </button>
            </div>
            <textarea
              value={code}
              onChange={(e) => handleCodeChange(e.target.value)}
              readOnly={!isEditing}
              className={`w-full h-[600px] p-6 font-mono text-sm bg-slate-900 text-slate-100 resize-none outline-none ${
                !isEditing ? 'cursor-default' : ''
              }`}
              spellCheck={false}
            />
          </div>
        )}
      </div>

      {/* Footer hint */}
      <div className="px-6 py-3 bg-slate-50 border-t border-slate-100">
        <p className="text-xs text-slate-500 text-center">
          💡 Edit the LaTeX code and click "Recompile" to update the PDF preview
        </p>
      </div>
    </motion.div>
  )
}
