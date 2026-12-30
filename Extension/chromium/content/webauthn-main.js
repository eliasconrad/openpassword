'use strict';
/* OpenPassword WebAuthn wrapper (MAIN world, document_start).
   Wraps navigator.credentials.create/get for publicKey requests and forwards them to the
   extension through window.postMessage -> content.js -> background -> app. When OpenPassword
   has no passkey, the user cancels, or the request is unsupported, the original browser API
   runs, so platform and security-key passkeys keep working. */
(() => {
  const creds = navigator.credentials;
  if (!creds || typeof window.PublicKeyCredential !== 'function' || window.__openPasswordWebAuthn) return;
  Object.defineProperty(window, '__openPasswordWebAuthn', { value: true });

  const origCreate = creds.create.bind(creds);
  const origGet = creds.get.bind(creds);
  const targetOrigin = location.origin === 'null' ? '*' : location.origin;
  const pending = new Map();
  let seq = 0;

  function toBytes(src) {
    if (src instanceof ArrayBuffer) return new Uint8Array(src);
    if (ArrayBuffer.isView(src)) return new Uint8Array(src.buffer, src.byteOffset, src.byteLength);
    return null;
  }
  function b64url(src) {
    const bytes = toBytes(src);
    if (!bytes) return null;
    let s = '';
    for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }
  function fromB64url(s) {
    if (typeof s !== 'string') return null;
    const pad = s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4);
    const bin = atob(pad);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out.buffer;
  }
  const descriptors = list => (Array.isArray(list) ? list : []).map(c => c && ({ type: c.type, id: b64url(c.id), transports: c.transports })).filter(c => c && c.id);

  window.addEventListener('message', event => {
    if (event.source !== window) return;
    const data = event.data;
    if (!data || data.__op !== 'webauthn-res' || !pending.has(data.id)) return;
    const resolve = pending.get(data.id);
    pending.delete(data.id);
    resolve(data.result || { fallback: true });
  });

  function ask(kind, options, signal) {
    return new Promise((resolve, reject) => {
      if (signal && signal.aborted) { reject(new DOMException('The operation was aborted.', 'AbortError')); return; }
      const id = 'op-' + (++seq) + '-' + Math.random().toString(36).slice(2);
      pending.set(id, resolve);
      if (signal) signal.addEventListener('abort', () => { if (pending.delete(id)) reject(new DOMException('The operation was aborted.', 'AbortError')); }, { once: true });
      window.postMessage({ __op: 'webauthn-req', id, kind, options }, targetOrigin);
    });
  }

  function define(target, props) {
    for (const [key, value] of Object.entries(props)) Object.defineProperty(target, key, { value, enumerable: true, configurable: true });
    return target;
  }

  function buildCredential(c, kind) {
    const rawId = fromB64url(c.rawId);
    const r = c.response;
    const clientDataJSON = fromB64url(r.clientDataJSON);
    let response;
    if (kind === 'create') {
      const proto = typeof AuthenticatorAttestationResponse === 'function' ? AuthenticatorAttestationResponse.prototype : Object.prototype;
      const attestationObject = fromB64url(r.attestationObject);
      const authenticatorData = fromB64url(r.authenticatorData);
      const publicKey = fromB64url(r.publicKey);
      const transports = (r.transports || []).slice();
      response = define(Object.create(proto), {
        clientDataJSON, attestationObject,
        getAuthenticatorData: () => authenticatorData.slice(0),
        getPublicKey: () => publicKey.slice(0),
        getPublicKeyAlgorithm: () => r.publicKeyAlgorithm,
        getTransports: () => transports.slice(),
        toJSON: () => ({ clientDataJSON: r.clientDataJSON, attestationObject: r.attestationObject, authenticatorData: r.authenticatorData, publicKey: r.publicKey, publicKeyAlgorithm: r.publicKeyAlgorithm, transports }),
      });
    } else {
      const proto = typeof AuthenticatorAssertionResponse === 'function' ? AuthenticatorAssertionResponse.prototype : Object.prototype;
      response = define(Object.create(proto), {
        clientDataJSON,
        authenticatorData: fromB64url(r.authenticatorData),
        signature: fromB64url(r.signature),
        userHandle: r.userHandle ? fromB64url(r.userHandle) : null,
        toJSON: () => ({ clientDataJSON: r.clientDataJSON, authenticatorData: r.authenticatorData, signature: r.signature, userHandle: r.userHandle || undefined }),
      });
    }
    const ext = c.clientExtensionResults || {};
    return define(Object.create(PublicKeyCredential.prototype), {
      id: c.id, rawId, type: 'public-key', response, authenticatorAttachment: c.authenticatorAttachment || 'platform',
      getClientExtensionResults: () => JSON.parse(JSON.stringify(ext)),
      toJSON: () => ({ id: c.id, rawId: c.rawId, type: 'public-key', authenticatorAttachment: c.authenticatorAttachment || 'platform', response: response.toJSON(), clientExtensionResults: ext }),
    });
  }

  function settle(result, kind, fallback) {
    if (result && result.credential) return buildCredential(result.credential, kind);
    if (result && result.error) throw new DOMException(result.message || 'The request failed.', result.error);
    return fallback();
  }

  const create = function create(options) {
    const pk = options && options.publicKey;
    if (!pk) return origCreate(options);
    let serial;
    try {
      serial = {
        challenge: b64url(pk.challenge),
        rp: pk.rp ? { id: pk.rp.id, name: pk.rp.name } : {},
        user: pk.user ? { id: b64url(pk.user.id), name: pk.user.name, displayName: pk.user.displayName } : null,
        pubKeyCredParams: (pk.pubKeyCredParams || []).map(p => ({ type: p.type, alg: p.alg })),
        excludeCredentials: descriptors(pk.excludeCredentials),
        authenticatorSelection: pk.authenticatorSelection || {},
        attestation: pk.attestation || 'none',
        extensions: pk.extensions && pk.extensions.credProps ? { credProps: true } : {},
      };
    } catch (_) { return origCreate(options); }
    return ask('create', serial, options.signal).then(result => settle(result, 'create', () => origCreate(options)));
  };

  const get = function get(options) {
    const pk = options && options.publicKey;
    // Conditional mediation (passkey autofill in the field) stays with the browser.
    if (!pk || options.mediation === 'conditional') return origGet(options);
    let serial;
    try {
      serial = {
        challenge: b64url(pk.challenge),
        rpId: pk.rpId,
        allowCredentials: descriptors(pk.allowCredentials),
        userVerification: pk.userVerification || 'preferred',
      };
    } catch (_) { return origGet(options); }
    return ask('get', serial, options.signal).then(result => settle(result, 'get', () => origGet(options)));
  };

  try {
    Object.defineProperty(creds, 'create', { value: create, configurable: true, writable: true });
    Object.defineProperty(creds, 'get', { value: get, configurable: true, writable: true });
  } catch (_) {}
})();
