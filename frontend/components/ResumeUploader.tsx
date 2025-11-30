'use client'

import { useCallback, useState } from 'react'
import { useDropzone } from 'react-dropzone'
import { Upload, FileText, X, CheckCircle } from 'lucide-react'
import { fileToBase64 } from '@/lib/utils'

interface ResumeUploaderProps {
  onUpload: (file: File, base64: string) => void
  isUploading?: boolean
}

export default function ResumeUploader({ onUpload, isUploading = false }: ResumeUploaderProps) {
  const [selectedFile, setSelectedFile] = useState<File | null>(null)

  const onDrop = useCallback(async (acceptedFiles: File[]) => {
    if (acceptedFiles.length > 0) {
      const file = acceptedFiles[0]
      setSelectedFile(file)
      
      try {
        const base64 = await fileToBase64(file)
        onUpload(file, base64)
      } catch (error) {
        console.error('Error converting file:', error)
      }
    }
  }, [onUpload])

  const { getRootProps, getInputProps, isDragActive } = useDropzone({
    onDrop,
    accept: {
      'application/pdf': ['.pdf'],
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document': ['.docx'],
      'application/msword': ['.doc'],
    },
    multiple: false,
    disabled: isUploading,
  })

  return (
    <div className="w-full">
      <div
        {...getRootProps()}
        className={`
          relative border-2 border-dashed rounded-2xl p-10 text-center cursor-pointer
          transition-all duration-300 overflow-hidden
          ${isDragActive 
            ? 'border-violet-500 bg-violet-50/50 dark:bg-violet-900/20' 
            : 'border-slate-300 dark:border-slate-600 bg-white dark:bg-slate-800 hover:border-violet-400 dark:hover:border-violet-500 hover:bg-violet-50/30 dark:hover:bg-violet-900/10'
          }
          ${isUploading ? 'opacity-50 cursor-not-allowed' : ''}
        `}
      >
        {/* Background Pattern */}
        <div className="absolute inset-0 -z-10">
          <div className="absolute inset-0 bg-[linear-gradient(to_right,#8080800a_1px,transparent_1px),linear-gradient(to_bottom,#8080800a_1px,transparent_1px)] bg-[size:16px_16px]"></div>
        </div>
        
        <input {...getInputProps()} />
        
        <div className="flex flex-col items-center gap-4">
          <div className={`
            w-20 h-20 rounded-2xl flex items-center justify-center transition-all duration-300 shadow-lg
            ${isDragActive 
              ? 'bg-gradient-to-r from-violet-500 to-purple-600 shadow-violet-500/30' 
              : selectedFile 
                ? 'bg-gradient-to-r from-green-500 to-emerald-600 shadow-green-500/30'
                : 'bg-gradient-to-r from-slate-100 to-slate-200'
            }
          `}>
            {selectedFile ? (
              <CheckCircle className="w-10 h-10 text-white" />
            ) : isDragActive ? (
              <Upload className="w-10 h-10 text-white animate-bounce" />
            ) : (
              <FileText className="w-10 h-10 text-slate-500" />
            )}
          </div>
          
          {selectedFile ? (
            <div className="space-y-2">
              <p className="text-lg font-semibold text-slate-900 dark:text-white">{selectedFile.name}</p>
              <p className="text-sm text-slate-500 dark:text-slate-400">{(selectedFile.size / 1024).toFixed(2)} KB</p>
              {!isUploading && (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation()
                    setSelectedFile(null)
                  }}
                  className="inline-flex items-center gap-1.5 text-sm text-rose-600 dark:text-rose-400 hover:text-rose-700 dark:hover:text-rose-300 font-medium"
                >
                  <X className="w-4 h-4" />
                  Remove file
                </button>
              )}
            </div>
          ) : (
            <div className="space-y-2">
              <p className="text-lg font-semibold text-slate-900 dark:text-white">
                {isDragActive ? 'Drop your resume here' : 'Upload Your Resume'}
              </p>
              <p className="text-sm text-slate-500 dark:text-slate-400">
                Drag & drop or <span className="text-violet-600 dark:text-violet-400 font-medium">click to browse</span>
              </p>
              <div className="flex items-center justify-center gap-2 mt-2">
                <span className="px-2.5 py-1 bg-slate-100 dark:bg-slate-700 rounded-lg text-xs font-medium text-slate-600 dark:text-slate-300">PDF</span>
                <span className="px-2.5 py-1 bg-slate-100 dark:bg-slate-700 rounded-lg text-xs font-medium text-slate-600 dark:text-slate-300">DOC</span>
                <span className="px-2.5 py-1 bg-slate-100 dark:bg-slate-700 rounded-lg text-xs font-medium text-slate-600 dark:text-slate-300">DOCX</span>
              </div>
            </div>
          )}
          
          {isUploading && (
            <div className="flex items-center gap-3 px-4 py-2 bg-violet-100 dark:bg-violet-900/50 rounded-xl">
              <div className="animate-spin rounded-full h-5 w-5 border-2 border-violet-600 dark:border-violet-400 border-t-transparent"></div>
              <span className="text-sm font-medium text-violet-700 dark:text-violet-300">Processing your resume...</span>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
