import { createHash } from 'node:crypto';

export class GatewayError extends Error {
  constructor(code, status = 409) {
    super(code);
    this.code = code;
    this.status = status;
  }
}

export function normalizeCustomerMessageId(value) {
  if (value == null) return null;
  if (typeof value === 'string' && /^[1-9][0-9]{0,15}$/.test(value)) value = Number(value);
  if (!Number.isSafeInteger(value) || value <= 0) throw new GatewayError('INVALID_MESSAGE', 400);
  return String(value);
}

function sendFingerprint({ recipient, text, media }, imageUrl) {
  return createHash('sha256').update(JSON.stringify([
    recipient, text, media ? [media.mimeType, media.base64, media.filename] : null, imageUrl,
  ])).digest('hex');
}

function sentResult(providerMessageId) {
  return { outcome: 'Sent', providerMessageId, retryable: false };
}

function logSendReplay() {
  console.error(JSON.stringify({
    marker: 'LOCAL_WA_SAFE_OBSERVABILITY', stage: 'session-send-replay', outcome: 'no-provider-call',
  }));
}

export class SessionManager {
  constructor(driverFactory, store, { pairingLifetimeMs = 45000 } = {}) {
    this.driverFactory = driverFactory;
    this.store = store;
    this.pairingLifetimeMs = pairingLifetimeMs;
    this.state = 'NotLinked';
    this.currentNumber = null;
    this.lastError = null;
    this.pairing = null;
    this.driver = null;
    this.busy = false;
    this.activeSend = null;
    this.saved = store.read();
    this.ackByProviderId = new Map(Object.entries(this.saved.ackByProviderId ?? {}));
    this.providerIdsByCustomerMessageId = new Map(Object.entries(this.saved.providerIdsByCustomerMessageId ?? {}));
    if (this.saved.linked) this.state = 'Disconnected';
    if (this.saved.loggedOut) this.state = 'LoggedOut';
  }

  status() {
    const readyToSend = this.state === 'Connected' && this.saved.linked && !!this.currentNumber;
    const gatewayAvailable = this.state !== 'Unavailable' && this.state !== 'Error' && this.state !== 'NotLinked';
    const ownerActionRequired = this.state === 'NotLinked' || this.state === 'LoggedOut' || this.state === 'Error' || (this.state === 'Disconnected' && !this.saved.linked);
    const warning = readyToSend ? null
      : this.state === 'Reconnecting' ? 'قناة واتساب المحلية تعيد الاتصال حاليًا. النظام يعمل بصورة طبيعية، وإرسال واتساب المحلي متوقف مؤقتًا.'
      : ownerActionRequired ? 'قناة واتساب المحلية تحتاج إلى إعادة ربط الحساب.'
      : this.state === 'Disconnected' ? 'واتساب المحلي غير متصل حاليًا.'
      : null;
    return {
      state: this.state,
      currentNumber: this.currentNumber,
      lastError: this.lastError,
      linked: this.saved.linked,
      operationalActivation: false,
      readyToSend,
      gatewayAvailable,
      ownerActionRequired,
      warning,
    };
  }

  linkMaterial() {
    if (!this.pairing || Date.now() >= this.pairing.expiresAt) return { kind: null, value: null, expiresAt: null };
    return { kind: 'qr', value: this.pairing.value, expiresAt: new Date(this.pairing.expiresAt).toISOString() };
  }

  persist(patch) {
    const saved = { ...this.saved, ...patch };
    this.store.write(saved);
    this.saved = saved;
  }

  async exclusive(action) {
    if (this.busy) throw new GatewayError('BUSY');
    this.busy = true;
    try { return await action(); }
    finally { this.busy = false; }
  }

  async restore() {
    if (this.saved.linked && this.saved.connect) await this.command('reconnect');
  }

  async command(action) {
    return this.exclusive(async () => {
      if (action === 'disconnect') {
        this.persist({ connect: false });
        await this.closeDriver();
        this.state = this.saved.linked ? 'Disconnected' : 'NotLinked';
      } else if (action === 'logout' || action === 'replace') {
        if (this.saved.linked && this.state !== 'Connected') throw new GatewayError('RECONNECT_REQUIRED');
        if (this.saved.linked) {
          await this.driver.logout();
        }
        await this.closeDriver();
        this.persist({ linked: false, connect: false, loggedOut: true });
        this.state = 'LoggedOut';
        if (action === 'replace') await this.start(false);
      } else if (action === 'link') {
        if (this.saved.linked) throw new GatewayError('ALREADY_LINKED');
        if (this.driver) throw new GatewayError('BUSY');
        await this.start(false);
      } else if (action === 'reconnect') {
        if (!this.saved.linked) throw new GatewayError('NOT_LINKED');
        if (this.state === 'Connected') return this.status();
        await this.closeDriver();
        await this.start(true);
      } else {
        throw new GatewayError('INVALID_ACTION', 400);
      }
      return this.status();
    });
  }

  async start(recovery) {
    this.state = recovery ? 'Reconnecting' : 'Linking';
    this.lastError = null;
    this.currentNumber = null;
    this.persist({ connect: true, loggedOut: false });
    const driver = this.driverFactory();
    this.driver = driver;
    const safely = (action) => (...args) => {
      if (this.driver !== driver) return;
      try { action(...args); }
      catch { this.state = 'Error'; this.lastError = 'SESSION_STORAGE_ERROR'; this.pairing = null; }
    };
    driver.on('qr', safely(value => {
      this.state = 'Linking';
      this.currentNumber = null;
      this.pairing = { value, expiresAt: Date.now() + this.pairingLifetimeMs };
    }));
    driver.on('ready', safely(number => {
      if (!/^[1-9][0-9]{7,14}$/.test(number ?? '')) {
        this.state = 'Error';
        this.lastError = 'CURRENT_NUMBER_UNCONFIRMED';
        this.pairing = null;
        return;
      }
      this.persist({ linked: true, connect: true, loggedOut: false });
      this.state = 'Connected';
      this.currentNumber = number;
      this.pairing = null;
      this.lastError = null;
    }));
    driver.on('disconnected', safely(loggedOut => {
      this.state = loggedOut ? 'LoggedOut' : 'Disconnected';
      this.currentNumber = null;
      this.pairing = null;
      this.lastError = loggedOut ? 'SESSION_LOGGED_OUT' : 'CONNECTION_LOST';
      if (loggedOut) this.persist({ linked: false, connect: false, loggedOut: true });
    }));
    driver.on('provider-id', safely((providerMessageId, customerMessageId) => {
      if (!providerMessageId || customerMessageId == null) return;
      const key = String(customerMessageId);
      if (Object.hasOwn(this.saved.sendFingerprintsByCustomerMessageId ?? {}, key)) return;
      this.providerIdsByCustomerMessageId.set(key, providerMessageId);
      this.persist({ providerIdsByCustomerMessageId: Object.fromEntries(this.providerIdsByCustomerMessageId) });
    }));
    driver.on('ack', safely((providerMessageId, ack) => {
      if (!providerMessageId || !ack) return;
      this.ackByProviderId.set(String(providerMessageId), ack);
      this.persist({ ackByProviderId: Object.fromEntries(this.ackByProviderId) });
    }));
    driver.on('failure', safely(() => {
      this.state = 'Error';
      this.currentNumber = null;
      this.pairing = null;
      this.lastError = 'SESSION_CONNECTION_FAILED';
    }));
    driver.initialize();
  }

  async closeDriver() {
    const driver = this.driver;
    this.driver = null;
    this.pairing = null;
    this.currentNumber = null;
    if (driver) await driver.destroy();
  }

  async stop() {
    await this.exclusive(() => this.closeDriver());
  }

  providerIdStatus(customerMessageId) {
    const normalizedCustomerMessageId = String(customerMessageId);
    const providerMessageId = this.providerIdsByCustomerMessageId.get(normalizedCustomerMessageId);
    if (!providerMessageId) return null;
    const ack = this.ackStatus(providerMessageId);
    if (ack && (ack.status === 'Sent' || ack.status === 'Delivered')
      && this.lastError === 'SEND_UNCONFIRMED') {
      this.lastError = null;
    }
    return ack ?? { providerMessageId, ackLevel: null, status: null, occurredAtUtc: null };
  }

  ackStatus(providerMessageId) {
    if (this.driver && typeof this.driver.getAckStatus === 'function') {
      const live = this.driver.getAckStatus(providerMessageId);
      if (live) return live;
    }
    return this.ackByProviderId.get(String(providerMessageId)) ?? null;
  }

  async send(message, { imageUrl = null, loadMedia } = {}) {
    const key = normalizeCustomerMessageId(message.customerMessageId);
    const fingerprint = key === null ? null : sendFingerprint(message, imageUrl);
    const fingerprints = this.saved.sendFingerprintsByCustomerMessageId ?? {};
    if (key !== null) {
      const active = this.activeSend;
      if (active?.key === key) {
        if (active.fingerprint !== fingerprint) throw new GatewayError('IDEMPOTENCY_CONFLICT');
        logSendReplay();
        return active.result;
      }
      if (Object.hasOwn(fingerprints, key)) {
        if (fingerprints[key] !== fingerprint) throw new GatewayError('IDEMPOTENCY_CONFLICT');
        logSendReplay();
        const providerMessageId = this.providerIdsByCustomerMessageId.get(key);
        if (typeof providerMessageId !== 'string' || !providerMessageId) throw new GatewayError('SEND_UNCONFIRMED', 502);
        return sentResult(providerMessageId);
      }
      if (this.providerIdsByCustomerMessageId.has(key)) throw new GatewayError('IDEMPOTENCY_CONFLICT');
    }

    if (this.busy) throw new GatewayError('BUSY');
    const result = this.exclusive(async () => {
      if (loadMedia) message = { ...message, media: await loadMedia() };
      if (this.state !== 'Connected' || !this.driver) throw new GatewayError('NOT_CONNECTED', 503);
      if (key !== null) {
        this.persist({ sendFingerprintsByCustomerMessageId: { ...fingerprints, [key]: fingerprint } });
      }
      try {
        const providerMessageId = await this.driver.send(message);
        if (typeof providerMessageId !== 'string' || !providerMessageId) throw new GatewayError('SEND_UNCONFIRMED', 502);
        if (key !== null) {
          this.persist({ providerIdsByCustomerMessageId: {
            ...Object.fromEntries(this.providerIdsByCustomerMessageId), [key]: providerMessageId,
          } });
          this.providerIdsByCustomerMessageId.set(key, providerMessageId);
        }
        return sentResult(providerMessageId);
      } catch (error) {
        this.lastError = 'SEND_UNCONFIRMED';
        console.error(JSON.stringify({
          marker: 'LOCAL_WA_SAFE_OBSERVABILITY',
          stage: 'session-send-failed',
          outcome: 'unconfirmed',
          errorCode: error instanceof GatewayError ? error.code : 'SEND_UNCONFIRMED',
        }));
        throw new GatewayError('SEND_UNCONFIRMED', 502);
      }
    });
    if (key === null) return result;
    this.activeSend = { key, fingerprint, result };
    try { return await result; }
    finally { if (this.activeSend?.result === result) this.activeSend = null; }
  }
}