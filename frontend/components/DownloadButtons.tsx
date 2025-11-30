'use client'

import { jsPDF } from 'jspdf'
import { Download, FileCode } from 'lucide-react'
import { useState } from 'react'

interface DownloadButtonsProps {
  coverLetterText: string
  fileName?: string
}

export default function DownloadButtons({ coverLetterText, fileName = 'cover_letter' }: DownloadButtonsProps) {
  const [downloading, setDownloading] = useState<'pdf' | 'tex' | null>(null)

  // Check if content is LaTeX
  const isLatex = coverLetterText.includes('\\documentclass') || 
                  coverLetterText.includes('\\begin{') ||
                  coverLetterText.includes('\\end{')

  // Extract plain text from LaTeX for PDF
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
      // If it's LaTeX code, we should use the backend API to generate PDF
      if (isLatex) {
        const response = await fetch('/api/latex/to-pdf', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            latexCode: coverLetterText,
            filename: fileName,
          }),
        });

        if (!response.ok) {
          throw new Error('PDF generation failed');
        }

        const blob = await response.blob();
        const url = window.URL.createObjectURL(blob);
        const link = document.createElement('a');
        link.href = url;
        link.download = `${fileName}.pdf`;
        link.click();
        window.URL.revokeObjectURL(url);
      } else {
        // Fallback for plain text using jsPDF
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
      }
    } catch (error) {
      console.error('Error generating PDF:', error)
      alert('Failed to generate PDF. Please try again.')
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
    </div>
  )
}
