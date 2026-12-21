import type { FastifyReply, FastifyRequest } from 'fastify'

type Bucket = { n: number; reset: number }
const buckets = new Map<string, Bucket>()

setInterval(() => {
  const t = Date.now()
  for (const [k, b] of buckets) if (b.reset < t) buckets.delete(k)
}, 60_000).unref()

/**
 * Fixed-window limiter, keyed by client IP unless told otherwise.
 * shortcut: in-memory and single-process; move to Redis if the bridge is ever scaled out.
 */
export function rateLimit(
  name: string,
  max: number,
  windowMs: number,
  key: (req: FastifyRequest) => string = (r) => r.ip,
) {
  return async (req: FastifyRequest, reply: FastifyReply): Promise<void> => {
    const k = `${name}:${key(req)}`
    const t = Date.now()
    let b = buckets.get(k)
    if (!b || b.reset < t) {
      b = { n: 0, reset: t + windowMs }
      buckets.set(k, b)
    }
    if (++b.n > max) {
      await reply
        .code(429)
        .header('Retry-After', String(Math.ceil((b.reset - t) / 1000)))
        .send({ error: 'rate_limited' })
    }
  }
}
