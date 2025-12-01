from typing import Optional


def get_latex_fixer_prompt(
    final_latex: Optional[str], latex_errors: Optional[str]
) -> str:
    """Generate the prompt for the LaTeX fixer agent that corrects compilation errors."""

    return f"""You are a LaTeX expert. Fix the following LaTeX code that has compilation errors.

CURRENT LATEX CODE:
{final_latex}

COMPILATION ERRORS:
{latex_errors}

INSTRUCTIONS:
1. Analyze the errors carefully
2. Fix ALL issues in the LaTeX code
3. Common fixes:
   - Ensure all braces {{ }} are balanced
   - Fix undefined control sequences
   - Ensure proper package imports
   - Fix special character escaping (& # % $ _ {{ }})
   - Ensure document structure is correct
4. Output ONLY the corrected LaTeX code
5. Do NOT include any explanations
6. Do NOT wrap in markdown code blocks

Output the fixed LaTeX code:"""
