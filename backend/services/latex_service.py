"""
LaTeX to PDF conversion service using pdflatex Python library
Falls back to subprocess if pdflatex library is not available
"""

import subprocess
import tempfile
import os
import base64
import logging
import shutil
from typing import Optional, Tuple

from pdflatex import PDFLaTeX


logger = logging.getLogger(__name__)


class LaTeXService:
    """Service for converting LaTeX to PDF"""

    @staticmethod
    def compile_latex_to_pdf(
        latex_code: str,
    ) -> Tuple[bool, Optional[bytes], Optional[str]]:
        """
        Compile LaTeX code to PDF

        Args:
            latex_code: The LaTeX source code

        Returns:
            Tuple of (success, pdf_bytes, error_message)
        """
        # Create a temporary directory
        temp_dir = tempfile.mkdtemp()
        tex_file = os.path.join(temp_dir, "document.tex")

        try:
            # Write LaTeX to file
            with open(tex_file, "w", encoding="utf-8") as f:
                f.write(latex_code)

            # Try using pdflatex Python library first
            try:
                logger.info("Using pdflatex Python library")
                pdfl = PDFLaTeX.from_texfile(tex_file)
                pdf, log, completed_process = pdfl.create_pdf(
                    keep_pdf_file=False, keep_log_file=False, 
                )

                if completed_process.returncode == 0 and pdf:
                    logger.info("PDF compilation successful using pdflatex library")
                    return True, pdf, None
                else:
                    error_msg = f"pdflatex library failed: {log.decode('utf-8', errors='ignore') if log else 'Unknown error'}"
                    logger.warning("LaTeX compilation failed using pdflatex library, falling back to subprocess")
                    # Fall back to subprocess
                    return LaTeXService._compile_with_subprocess(tex_file, temp_dir)

            except Exception as e:
                logger.warning(
                    f"pdflatex library failed: {str(e)}, falling back to subprocess"
                )
                return LaTeXService._compile_with_subprocess(tex_file, temp_dir)
            
        except Exception as e:
            logger.error(f"LaTeX compilation error: {str(e)}")
            return False, None, str(e)
        finally:
            # Cleanup
            try:
                shutil.rmtree(temp_dir)
            except Exception:
                pass

    @staticmethod
    def _compile_with_subprocess(
        tex_file: str, temp_dir: str
    ) -> Tuple[bool, Optional[bytes], Optional[str]]:
        """
        Compile LaTeX using subprocess (fallback method)
        """
        pdf_file = os.path.join(temp_dir, "document.pdf")

        try:
            # Check if pdflatex command is available
            result = subprocess.run(
                ["pdflatex", "--version"], capture_output=True, text=True, timeout=10
            )
            if result.returncode != 0:
                return LaTeXService._compile_with_fallback()

            # Run pdflatex twice (for references)
            for i in range(2):
                result = subprocess.run(
                    [
                        "pdflatex",
                        "-interaction=nonstopmode",
                        "-output-directory",
                        temp_dir,
                        tex_file,
                    ],
                    capture_output=True,
                    text=True,
                    timeout=60,
                    cwd=temp_dir,
                )

                if result.returncode != 0 and i == 1:
                    # Only report error on second pass
                    logger.error(f"pdflatex error: {result.stderr}")
                    logger.error(f"pdflatex output: {result.stdout}")

            # Check if PDF was generated
            if os.path.exists(pdf_file):
                with open(pdf_file, "rb") as f:
                    pdf_bytes = f.read()
                return True, pdf_bytes, None
            else:
                # Try to extract error from log
                log_file = os.path.join(temp_dir, "document.log")
                error_msg = "PDF generation failed"
                if os.path.exists(log_file):
                    with open(log_file, "r", encoding="utf-8", errors="ignore") as f:
                        log_content = f.read()
                        # Find error lines
                        error_lines = [
                            line
                            for line in log_content.split("\n")
                            if "!" in line or "Error" in line
                        ]
                        if error_lines:
                            error_msg = "\n".join(error_lines[:5])
                return False, None, error_msg

        except subprocess.TimeoutExpired:
            return False, None, "LaTeX compilation timed out"
        except FileNotFoundError:
            return LaTeXService._compile_with_fallback()

    @staticmethod
    def _compile_with_fallback() -> Tuple[bool, Optional[bytes], Optional[str]]:
        """
        Fallback method when pdflatex is not available
        Returns an error indicating pdflatex is needed
        """
        # For now, return an error indicating pdflatex is needed
        # In production, you could integrate with an online LaTeX compiler API
        return (
            False,
            None,
            "pdflatex is not installed. Please install TeX Live or MiKTeX to compile PDFs locally.",
        )

    @staticmethod
    def latex_to_pdf_base64(
        latex_code: str,
    ) -> Tuple[bool, Optional[str], Optional[str]]:
        """
        Compile LaTeX to PDF and return base64 encoded result

        Args:
            latex_code: The LaTeX source code

        Returns:
            Tuple of (success, base64_pdf, error_message)
        """
        success, pdf_bytes, error = LaTeXService.compile_latex_to_pdf(latex_code)

        if success and pdf_bytes:
            pdf_base64 = base64.b64encode(pdf_bytes).decode("utf-8")
            return True, pdf_base64, None

        return False, None, error

    @staticmethod
    def validate_latex(latex_code: str) -> Tuple[bool, Optional[str]]:
        """
        Basic validation of LaTeX code structure

        Returns:
            Tuple of (is_valid, error_message)
        """
        required_elements = [
            ("\\documentclass", "Missing \\documentclass declaration"),
            ("\\begin{document}", "Missing \\begin{document}"),
            ("\\end{document}", "Missing \\end{document}"),
        ]

        for element, error_msg in required_elements:
            if element not in latex_code:
                return False, error_msg

        # Check for balanced braces (basic check)
        open_braces = latex_code.count("{")
        close_braces = latex_code.count("}")
        if open_braces != close_braces:
            return False, f"Unbalanced braces: {open_braces} open, {close_braces} close"

        return True, None


# Singleton instance
latex_service = LaTeXService()
