from PyPDF2 import PdfReader
import io


def extract_text_from_pdf(file_content: bytes) -> str:
    """
    Extract text from PDF file content

    Args:
        file_content: PDF file as bytes

    Returns:
        Extracted text from PDF
    """
    try:
        pdf_file = io.BytesIO(file_content)
        pdf_reader = PdfReader(pdf_file)

        text_parts = []
        for page in pdf_reader.pages:
            text = page.extract_text()
            if text:
                text_parts.append(text)

        return "\n\n".join(text_parts)

    except Exception as e:
        raise ValueError(f"Error extracting text from PDF: {str(e)}")
