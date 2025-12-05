import { NextResponse } from 'next/server';

export async function POST(request: Request) {
  try {
    const { latexCode, filename = 'cover_letter' } = await request.json();
    
    if (!latexCode) {
      return NextResponse.json(
        { error: 'LaTeX code is required' },
        { status: 400 }
      );
    }

    // Call the latex-online service
    // Using the service name 'latex-online' defined in docker-compose
    const latexOnlineUrl = `${process.env.LATEX_ONLINE_URL}/compile?text=${encodeURIComponent(
      latexCode
    )}&download=${filename}.pdf`;
    // const latexOnlineUrl = `http://latex-online:2700/compile?text=${encodeURIComponent(latexCode)}&download=${filename}.pdf`;
    
    const response = await fetch(latexOnlineUrl);

    if (!response.ok) {
      const errorText = await response.text();
      throw new Error(`LaTeX compilation failed: ${errorText}`);
    }

    const pdfBuffer = await response.arrayBuffer();

    return new NextResponse(pdfBuffer, {
      headers: {
        'Content-Type': 'application/pdf',
        'Content-Disposition': `attachment; filename="${filename}.pdf"`,
        'Cache-Control': 'no-cache',
      },
    });

  } catch (error: any) {
    console.error('LaTeX to PDF conversion error:', error);
    
    return NextResponse.json(
      { 
        error: 'PDF conversion failed', 
        details: error.message || 'Unknown error occurred'
      },
      { status: 500 }
    );
  }
}
