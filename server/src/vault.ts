import crypto from 'node:crypto'
import { config } from './config'
import { db } from './db'

/**
 * Encrypts WhatsApp credentials at rest (AES-256-GCM, key derived from CTM_SECRET), so a
 * stolen bridge.db or backup alone cannot hijack a linked WhatsApp account.
 * Rotating CTM_SECRET makes stored sessions unreadable: users must re-pair.
 */
const PREFIX = 'v1:'
const key = Buffer.from(
  crypto.hkdfSync('sha256', config.secret, 'ctm-vault', 'auth-keys', 32),
)

export function seal(plain: string): string {
  const iv = crypto.randomBytes(12)
  const c = crypto.createCipheriv('aes-256-gcm', key, iv)
  const ct = Buffer.concat([c.update(plain, 'utf8'), c.final()])
  return PREFIX + Buffer.concat([iv, c.getAuthTag(), ct]).toString('base64')
}

/** Legacy plaintext rows (no prefix) are returned as-is and re-sealed by migrateAuthKeys(). */
export function open(stored: string): string {
  if (!stored.startsWith(PREFIX)) return stored
  const raw = Buffer.from(stored.slice(PREFIX.length), 'base64')
  const d = crypto.createDecipheriv('aes-256-gcm', key, raw.subarray(0, 12))
  d.setAuthTag(raw.subarray(12, 28))
  return Buffer.concat([d.update(raw.subarray(28)), d.final()]).toString('utf8')
}

/** One-shot upgrade of rows written before encryption existed. */
export function migrateAuthKeys(): number {
  const rows = db
    .prepare<[], { session_id: string; category: string; key_id: string; value: string }>(
      `SELECT session_id, category, key_id, value FROM auth_keys WHERE value NOT LIKE '${PREFIX}%'`,
    )
    .all()
  const upd = db.prepare(
    'UPDATE auth_keys SET value = ? WHERE session_id = ? AND category = ? AND key_id = ?',
  )
  db.transaction(() => {
    for (const r of rows) upd.run(seal(r.value), r.session_id, r.category, r.key_id)
  })()
  return rows.length
}
