import { NextResponse } from 'next/server';

export async function POST(request: Request) {
  try {
    const { latexCode } = await request.json();
    
    if (!latexCode) {
      return NextResponse.json(
        { error: 'LaTeX code is required' },
        { status: 400 }
      );
    }

    // Call the latex-online service to compile
    const latexOnlineUrl = `${process.env.LATEX_ONLINE_URL}/compile?text=${encodeURIComponent(
      latexCode
    )}`;

    // const latexOnlineUrl = `http://latex-online:2700/compile?text=${encodeURIComponent(latexCode)}`;
    
    const response = await fetch(latexOnlineUrl);

    if (!response.ok) {
      const errorText = await response.text();
      return NextResponse.json({
        success: false,
        error: `LaTeX compilation failed: ${errorText}`,
        pdf_base64: null,
      });
    }

    const pdfBuffer = await response.arrayBuffer();
    
    // Convert to base64
    const base64 = Buffer.from(pdfBuffer).toString('base64');

    return NextResponse.json({
      success: true,
      pdf_base64: base64,
      error: null,
    });

  } catch (error: any) {
    console.error('LaTeX compilation error:', error);
    
    return NextResponse.json({
      success: false,
      error: error.message || 'Unknown error occurred during compilation',
      pdf_base64: null,
    });
  }
}
