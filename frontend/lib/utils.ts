export function extractCoverLetter(text: string): string | null {
  const regex = /\/coverletter-begins\s*([\s\S]*?)\s*\/coverletter-ends/i
  const match = text.match(regex)
  return match ? match[1].trim() : null
}

export function formatCoverLetterAsHTML(text: string): string {
  // Convert plain text to HTML with proper formatting
  const lines = text.split('\n')
  let html = ''
  
  for (const line of lines) {
    const trimmed = line.trim()
    if (trimmed === '') {
      html += '<br/>'
    } else {
      html += `<p class="mb-4">${trimmed}</p>`
    }
  }
  
  return html
}

export function fileToBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.readAsDataURL(file)
    reader.onload = () => {
      const result = reader.result as string
      // Remove data:...;base64, prefix
      const base64 = result.split(',')[1]
      resolve(base64)
    }
    reader.onerror = error => reject(error)
  })
}

export function formatDate(dateString: string): string {
  const date = new Date(dateString)
  const now = new Date()
  const diffMs = now.getTime() - date.getTime()
  const diffMins = Math.floor(diffMs / 60000)
  const diffHours = Math.floor(diffMs / 3600000)
  const diffDays = Math.floor(diffMs / 86400000)
  
  if (diffMins < 1) return 'Just now'
  if (diffMins < 60) return `${diffMins}m ago`
  if (diffHours < 24) return `${diffHours}h ago`
  if (diffDays < 7) return `${diffDays}d ago`
  
  return date.toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
    year: date.getFullYear() !== now.getFullYear() ? 'numeric' : undefined,
  })
}
