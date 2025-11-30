'use client'

import { jsPDF } from 'jspdf'
import { Document, Packer, Paragraph, TextRun } from 'docx'
import { Download, FileText, FileCode } from 'lucide-react'
import { useState } from 'react'

interface DownloadButtonsProps {
  coverLetterText: string
  fileName?: string
}

export default function DownloadButtons({ coverLetterText, fileName = 'cover_letter' }: DownloadButtonsProps) {
  const [downloading, setDownloading] = useState<'pdf' | 'docx' | 'tex' | null>(null)

  // Check if content is LaTeX
  const isLatex = coverLetterText.includes('\\documentclass') || 
                  coverLetterText.includes('\\begin{') ||
                  coverLetterText.includes('\\end{')

  // Extract plain text from LaTeX for PDF/DOCX
  const getPlainText = (latex: string) => {
    if (!isLatex) return latex
    
    let text = latex
      .replace(/\\documentclass.*?\n/g, '')
      .replace(/\\usepackage.*?\n/g, '')
      .replace(/\\geometry\{[\s\S]*?\}/g, '')
      .replace(/\\definecolor\{[\s\S]*?\}/g, '')
      .replace(/\\begin\{document\}/g, '')
      .replace(/\\end\{document\}/g, '')
      .replace(/\\begin\{letter\}\{[\s\S]*?\}/g, '')
      .replace(/\\end\{letter\}/g, '')
      .replace(/\\date\{(.*?)\}/g, '$1\n\n')
      .replace(/\\opening\{(.*?)\}/g, '$1\n\n')
      .replace(/\\closing\{(.*?)\}/g, '\n\n$1')
      .replace(/\\vspace\{.*?\}/g, '')
      .replace(/\\textbf\{(.*?)\}/g, '$1')
      .replace(/\\\\/g, '\n')
      .replace(/\n{3,}/g, '\n\n')
      .trim()
    
    return text
  }

  const downloadAsPDF = async () => {
    setDownloading('pdf')
    try {
      const doc = new jsPDF()
      const plainText = getPlainText(coverLetterText)
      
      // Set font and styling
      doc.setFont('helvetica')
      doc.setFontSize(11)
      
      // Split text into lines and add to PDF
      const lines = doc.splitTextToSize(plainText, 170)
      doc.text(lines, 20, 20)
      
      // Save PDF
      doc.save(`${fileName}.pdf`)
    } catch (error) {
      console.error('Error generating PDF:', error)
    } finally {
      setDownloading(null)
    }
  }

  const downloadAsDOCX = async () => {
    setDownloading('docx')
    try {
      const plainText = getPlainText(coverLetterText)
      // Split text into paragraphs
      const paragraphs = plainText.split('\n').filter(line => line.trim())
      
      const doc = new Document({
        sections: [{
          properties: {},
          children: paragraphs.map(text => 
            new Paragraph({
              children: [new TextRun(text)],
              spacing: { after: 200 },
            })
          ),
        }],
      })
      
      // Generate and download
      const blob = await Packer.toBlob(doc)
      const url = window.URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = `${fileName}.docx`
      link.click()
      window.URL.revokeObjectURL(url)
    } catch (error) {
      console.error('Error generating DOCX:', error)
    } finally {
      setDownloading(null)
    }
  }

  const downloadAsTeX = () => {
    setDownloading('tex')
    try {
      const blob = new Blob([coverLetterText], { type: 'text/x-latex' })
      const url = window.URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = `${fileName}.tex`
      link.click()
      window.URL.revokeObjectURL(url)
    } catch (error) {
      console.error('Error downloading TeX:', error)
    } finally {
      setDownloading(null)
    }
  }

  return (
    <div className="flex flex-wrap gap-3 justify-center">
      {/* LaTeX Download - Only show if content is LaTeX */}
      {isLatex && (
        <button
          onClick={downloadAsTeX}
          disabled={downloading !== null}
          className="flex items-center gap-2 px-5 py-2.5 bg-gradient-to-r from-violet-600 to-purple-600 hover:from-violet-700 hover:to-purple-700 text-white font-semibold rounded-xl shadow-lg shadow-violet-500/25 hover:shadow-xl hover:shadow-violet-500/30 transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed"
        >
          {downloading === 'tex' ? (
            <>
              <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
              <span>Downloading...</span>
            </>
          ) : (
            <>
              <FileCode className="w-5 h-5" />
              <span>Download .tex</span>
            </>
          )}
        </button>
      )}

      <button
        onClick={downloadAsPDF}
        disabled={downloading !== null}
        className="flex items-center gap-2 px-5 py-2.5 bg-gradient-to-r from-rose-600 to-red-600 hover:from-rose-700 hover:to-red-700 text-white font-semibold rounded-xl shadow-lg shadow-rose-500/25 hover:shadow-xl hover:shadow-rose-500/30 transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {downloading === 'pdf' ? (
          <>
            <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
            <span>Generating...</span>
          </>
        ) : (
          <>
            <Download className="w-5 h-5" />
            <span>Download PDF</span>
          </>
        )}
      </button>

      <button
        onClick={downloadAsDOCX}
        disabled={downloading !== null}
        className="flex items-center gap-2 px-5 py-2.5 bg-gradient-to-r from-blue-600 to-cyan-600 hover:from-blue-700 hover:to-cyan-700 text-white font-semibold rounded-xl shadow-lg shadow-blue-500/25 hover:shadow-xl hover:shadow-blue-500/30 transition-all duration-200 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {downloading === 'docx' ? (
          <>
            <div className="animate-spin rounded-full h-4 w-4 border-b-2 border-white"></div>
            <span>Generating...</span>
          </>
        ) : (
          <>
            <FileText className="w-5 h-5" />
            <span>Download DOCX</span>
          </>
        )}
      </button>
    </div>
  )
}
