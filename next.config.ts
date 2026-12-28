import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Next no debe reescribir AGENTS.md: contiene las reglas propias del proyecto.
  agentRules: false,
  experimental: { agentUpgrade: false },
};

export default nextConfig;
