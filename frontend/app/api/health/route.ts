/**
 * Health Check API Route for ECS/ALB
 *
 * This endpoint is called by the Application Load Balancer (ALB)
 * to determine if the container is healthy and ready to receive traffic.
 * Used for blue-green deployment health validation.
 */

import { NextResponse } from "next/server";

export async function GET() {
  // Return health status with timestamp and version info
  return NextResponse.json({
    status: "healthy",
    timestamp: new Date().toISOString(),
    version: process.env.APP_VERSION || "1.0.0",
    environment: process.env.NODE_ENV || "production",
    uptime: process.uptime(),
  });
}
