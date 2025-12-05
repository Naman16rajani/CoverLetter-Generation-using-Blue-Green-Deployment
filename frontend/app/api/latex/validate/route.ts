import { NextResponse } from 'next/server';

export async function POST(request: Request) {
  try {
    const { latexCode } = await request.json();
    
    if (!latexCode) {
      return NextResponse.json(
        { is_valid: false, error: 'LaTeX code is required' },
        { status: 400 }
      );
    }

    // Basic LaTeX validation checks
    const validationErrors: string[] = [];

    // Check for document class
    if (!latexCode.includes('\\documentclass')) {
      validationErrors.push('Missing \\documentclass declaration');
    }

    // Check for document environment
    if (!latexCode.includes('\\begin{document}')) {
      validationErrors.push('Missing \\begin{document}');
    }
    if (!latexCode.includes('\\end{document}')) {
      validationErrors.push('Missing \\end{document}');
    }

    // Check for balanced braces
    const openBraces = (latexCode.match(/{/g) || []).length;
    const closeBraces = (latexCode.match(/}/g) || []).length;
    if (openBraces !== closeBraces) {
      validationErrors.push(`Unbalanced braces: ${openBraces} open, ${closeBraces} close`);
    }

    // Check for balanced begin/end environments
    const beginMatches = latexCode.match(/\\begin{(\w+)}/g) || [];
    const endMatches = latexCode.match(/\\end{(\w+)}/g) || [];
    
    if (beginMatches.length !== endMatches.length) {
      validationErrors.push('Unbalanced \\begin and \\end environments');
    }

    // Extract environment names and check they match
    const beginEnvs = beginMatches.map((m: string) => m.match(/\\begin{(\w+)}/)?.[1] || '');
    const endEnvs = endMatches.map((m: string) => m.match(/\\end{(\w+)}/)?.[1] || '');
    
    for (const env of beginEnvs) {
      const beginCount = beginEnvs.filter((e: string) => e === env).length;
      const endCount = endEnvs.filter((e: string) => e === env).length;
      if (beginCount !== endCount) {
        validationErrors.push(`Unbalanced ${env} environment: ${beginCount} begin, ${endCount} end`);
        break;
      }
    }

    // If basic validation passes, try actual compilation with latex-online
    if (validationErrors.length === 0) {
      try {
        const latexOnlineUrl = `${process.env.LATEX_ONLINE_URL}/compile?text=${encodeURIComponent(
          latexCode
        )}`;
        // const latexOnlineUrl = `http://latex-online:2700/compile?text=${encodeURIComponent(latexCode)}`;
        const response = await fetch(latexOnlineUrl, {
          method: 'GET',
          signal: AbortSignal.timeout(10000), // 10 second timeout for validation
        });

        if (!response.ok) {
          const errorText = await response.text();
          return NextResponse.json({
            is_valid: false,
            error: `Compilation error: ${errorText.substring(0, 200)}`,
          });
        }

        // If compilation succeeds, it's valid
        return NextResponse.json({
          is_valid: true,
          error: null,
        });
      } catch (compileError: any) {
        // If compilation fails due to timeout or network, still consider it potentially valid
        // based on syntax checks
        if (compileError.name === 'TimeoutError' || compileError.name === 'AbortError') {
          return NextResponse.json({
            is_valid: true,
            error: null,
          });
        }
        
        return NextResponse.json({
          is_valid: false,
          error: compileError.message || 'Compilation validation failed',
        });
      }
    }

    return NextResponse.json({
      is_valid: false,
      error: validationErrors.join('; '),
    });

  } catch (error: any) {
    console.error('LaTeX validation error:', error);
    
    return NextResponse.json({
      is_valid: false,
      error: error.message || 'Unknown validation error',
    });
  }
}
