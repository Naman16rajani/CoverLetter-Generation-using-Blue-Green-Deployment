from docx import Document
import io


def extract_text_from_docx(file_content: bytes) -> str:
    """
    Extract text from DOCX file content

    Args:
        file_content: DOCX file as bytes

    Returns:
        Extracted text from DOCX
    """
    try:
        docx_file = io.BytesIO(file_content)
        doc = Document(docx_file)

        text_parts = []
        for paragraph in doc.paragraphs:
            if paragraph.text.strip():
                text_parts.append(paragraph.text)

        return "\n\n".join(text_parts)

    except Exception as e:
        raise ValueError(f"Error extracting text from DOCX: {str(e)}")
