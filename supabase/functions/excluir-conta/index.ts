import { createClient } from "npm:@supabase/supabase-js@2";

// Apaga a conta de quem chama (e, por cascata, profiles e consumos).
// Só responde para os endereços onde o app está publicado.
const origens = new Set([
  "https://joaov-ruiz.github.io",
  "https://monstrometro.ruizbarboza.workers.dev",
]);
const cors = (req: Request) => {
  const o = req.headers.get("Origin") ?? "";
  return {
    "Access-Control-Allow-Origin": origens.has(o) ? o : "https://joaov-ruiz.github.io",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
};
const json = (req: Request, corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...cors(req), "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return json(req, { erro: "método não permitido" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  // quem é o usuário vem do token dele, nunca do corpo da requisição
  const doUsuario = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: { user }, error } = await doUsuario.auth.getUser();
  if (error || !user) return json(req, { erro: "não autenticado" }, 401);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { error: falha } = await admin.auth.admin.deleteUser(user.id);
  if (falha) { console.error(falha); return json(req, { erro: "não consegui apagar" }, 500); }
  return json(req, { ok: true });
});
