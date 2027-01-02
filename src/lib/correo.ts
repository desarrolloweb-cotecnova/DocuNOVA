import "server-only";

/**
 * Correo saliente por Resend (spec 012), con las mismas variables que CrediNOVA.
 * Sin ellas no se envía nada y la aplicación sigue funcionando. Ver
 * docs/VENTANILLA.md.
 */
export function correoConfigurado(): boolean {
  return Boolean(process.env.RESEND_API_KEY && process.env.RESEND_FROM_EMAIL);
}

/** Envía un correo; devuelve false si no está configurado o falló. */
export async function enviarCorreo(mensaje: {
  para: string;
  asunto: string;
  texto: string;
  html: string;
}): Promise<boolean> {
  if (!correoConfigurado()) return false;
  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        authorization: `Bearer ${process.env.RESEND_API_KEY}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        from: `Ventanilla Cotecnova <${process.env.RESEND_FROM_EMAIL}>`,
        to: [mensaje.para],
        subject: mensaje.asunto,
        text: mensaje.texto,
        html: mensaje.html,
      }),
      signal: AbortSignal.timeout(10_000),
    });
    // Clave o dominio sin verificar, o cupo diario agotado (429).
    if (!res.ok) {
      console.error("Resend rechazó el correo:", res.status, await res.text());
    }
    return res.ok;
  } catch (e) {
    console.error("No se pudo enviar el correo:", (e as Error).message);
    return false;
  }
}
