import { NextResponse } from 'next/server';
import { exec } from 'child_process';
import { promisify } from 'util';
import fs from 'fs/promises';
import path from 'path';
import os from 'os';

const execPromise = promisify(exec);

export async function POST(request: Request) {
  let tempDir: string | null = null;
  
  try {
    const { latexCode, filename = 'cover_letter' } = await request.json();
    
    if (!latexCode) {
      return NextResponse.json(
        { error: 'LaTeX code is required' },
        { status: 400 }
      );
    }
    
    // Create a unique temp directory to avoid conflicts
    tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'latex-'));
    
    const inputPath = path.join(tempDir, `${filename}.tex`);
    const outputPath = path.join(tempDir, `${filename}.docx`);
    
    // Write LaTeX file
    await fs.writeFile(inputPath, latexCode, 'utf-8');
    
    // Convert LaTeX to DOCX using pandoc
    await execPromise(
      `pandoc "${inputPath}" -o "${outputPath}" -f latex`,
      { timeout: 60000 } // 60 second timeout
    );
    
    // Check if DOCX was created
    try {
      await fs.access(outputPath);
    } catch {
      return NextResponse.json(
        { error: 'DOCX generation failed - output file not created' },
        { status: 500 }
      );
    }
    
    // Read the generated DOCX
    const docxBuffer = await fs.readFile(outputPath);
    
    // Clean up temp files
    await cleanupTempDir(tempDir);
    
    return new NextResponse(docxBuffer, {
      headers: {
        'Content-Type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'Content-Disposition': `attachment; filename="${filename}.docx"`,
        'Cache-Control': 'no-cache',
      },
    });
  } catch (error: any) {
    console.error('LaTeX to DOCX conversion error:', error);
    
    // Clean up on error
    if (tempDir) {
      await cleanupTempDir(tempDir).catch(() => {});
    }
    
    return NextResponse.json(
      { 
        error: 'DOCX conversion failed', 
        details: error.message || 'Unknown error occurred'
      },
      { status: 500 }
    );
  }
}

async function cleanupTempDir(dirPath: string) {
  try {
    const files = await fs.readdir(dirPath);
    await Promise.all(
      files.map(file => fs.unlink(path.join(dirPath, file)).catch(() => {}))
    );
    await fs.rmdir(dirPath);
  } catch {
    // Ignore cleanup errors
  }
}
