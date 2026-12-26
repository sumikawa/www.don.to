var SECRET_PASSWORD_STORAGE_KEY = 'secret-page-password';

function loadSavedSecretPassword() {
  try {
    return window.localStorage.getItem(SECRET_PASSWORD_STORAGE_KEY) || '';
  } catch (_error) {
    try {
      return window.sessionStorage.getItem(SECRET_PASSWORD_STORAGE_KEY) || '';
    } catch (_sessionError) {
      return '';
    }
  }
}

function saveSecretPassword(password) {
  if (!password) return;

  try {
    window.localStorage.setItem(SECRET_PASSWORD_STORAGE_KEY, password);
  } catch (_error) {
    try {
      window.sessionStorage.setItem(SECRET_PASSWORD_STORAGE_KEY, password);
    } catch (_sessionError) {
      // Ignore storage errors in restricted browsing modes.
    }
  }
}

function clearSavedSecretPassword() {
  try {
    window.localStorage.removeItem(SECRET_PASSWORD_STORAGE_KEY);
  } catch (_error) {
    // Ignore storage errors.
  }

  try {
    window.sessionStorage.removeItem(SECRET_PASSWORD_STORAGE_KEY);
  } catch (_sessionError) {
    // Ignore storage errors.
  }
}

function base64ToBytes(base64) {
  var binary = window.atob(base64);
  var bytes = new Uint8Array(binary.length);

  for (var i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }

  return bytes;
}

async function deriveSecretPageKey(password, salt, iterations) {
  var material = await window.crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(password),
    'PBKDF2',
    false,
    ['deriveKey']
  );

  return window.crypto.subtle.deriveKey(
    {
      name: 'PBKDF2',
      salt: salt,
      iterations: iterations,
      hash: 'SHA-256'
    },
    material,
    {
      name: 'AES-GCM',
      length: 256
    },
    false,
    ['decrypt']
  );
}

async function decryptSecretCiphertext(key, ivBase64, ciphertextBase64) {
  var iv = base64ToBytes(ivBase64);
  var ciphertext = base64ToBytes(ciphertextBase64);
  var plaintext = await window.crypto.subtle.decrypt(
    {
      name: 'AES-GCM',
      iv: iv
    },
    key,
    ciphertext
  );

  return new TextDecoder().decode(plaintext);
}

async function decryptSecretPage(payload, password) {
  var salt = base64ToBytes(payload.salt);
  var key = await deriveSecretPageKey(password, salt, payload.iterations);
  return decryptSecretCiphertext(key, payload.iv, payload.ciphertext);
}

async function decryptSecretBlocks(payload, password) {
  var salt = base64ToBytes(payload.salt);
  var key = await deriveSecretPageKey(password, salt, payload.iterations);

  return Promise.all(payload.blocks.map(async function (block) {
    var html = await decryptSecretCiphertext(key, block.iv, block.ciphertext);
    return {
      id: block.id,
      html: html
    };
  }));
}

function canUseSecretCrypto() {
  return Boolean(
    window.crypto &&
    window.crypto.subtle &&
    typeof TextEncoder !== 'undefined' &&
    typeof TextDecoder !== 'undefined'
  );
}

function showSecretGateMessage(messageEl, text) {
  messageEl.textContent = text;
  messageEl.classList.add('secret-gate__message--visible');
}

function clearSecretGateMessage(messageEl) {
  messageEl.textContent = '';
  messageEl.classList.remove('secret-gate__message--visible');
}

function unlockSecretPage(html) {
  var container = document.getElementById('secret-page-content');
  if (!container) return;

  container.innerHTML = html;
  document.body.classList.remove('secret-locked');
  document.dispatchEvent(new CustomEvent('secret-page:unlock', {
    detail: {
      container: container,
      containers: [container]
    }
  }));
}

function unlockSecretBlocks(decryptedBlocks) {
  var unlockedContainers = [];

  decryptedBlocks.forEach(function (entry) {
    var details = document.querySelector('.secret-block[data-secret-block-id="' + entry.id + '"]');
    if (!details) return;

    var content = details.querySelector('.secret-block__content');
    if (!content) return;

    content.innerHTML = entry.html;
    details.dataset.secretUnlocked = 'true';
    details.classList.add('secret-block--unlocked');

    var hint = details.querySelector('.secret-block__hint');
    if (hint) {
      hint.textContent = 'クリックで開閉';
    }

    details.open = true;
    unlockedContainers.push(content);
  });

  if (unlockedContainers.length > 0) {
    document.dispatchEvent(new CustomEvent('secret-page:unlock', {
      detail: {
        containers: unlockedContainers
      }
    }));
  }
}

function initializeSecretGate() {
  var body = document.body;
  if (!body || body.dataset.secretPage !== 'true') return;

  var payloadElement = document.getElementById('secret-page-payload');
  var form = document.getElementById('secret-gate-form');
  var input = document.getElementById('secret-gate-password');
  var message = document.getElementById('secret-gate-message');

  if (!payloadElement || !form || !input || !message) return;

  if (!canUseSecretCrypto()) {
    showSecretGateMessage(message, 'This browser cannot decrypt protected pages.');
    return;
  }

  var payload;
  try {
    payload = JSON.parse(payloadElement.textContent);
  } catch (_error) {
    showSecretGateMessage(message, 'This page payload is invalid.');
    return;
  }

  var savedPassword = loadSavedSecretPassword();
  if (savedPassword) {
    decryptSecretPage(payload, savedPassword).then(function (html) {
      unlockSecretPage(html);
    }).catch(function () {
      clearSavedSecretPassword();
      input.focus();
    });
  } else {
    input.focus();
  }

  form.addEventListener('submit', async function (event) {
    event.preventDefault();
    clearSecretGateMessage(message);

    try {
      var password = input.value;
      var html = await decryptSecretPage(payload, password);
      saveSecretPassword(password);
      input.value = '';
      unlockSecretPage(html);
    } catch (_error) {
      showSecretGateMessage(message, 'Incorrect password.');
      input.select();
    }
  });
}

function initializeSecretBlocks() {
  var body = document.body;
  if (!body || body.dataset.secretBlocks !== 'true') return;

  var payloadElement = document.getElementById('secret-blocks-payload');
  var gate = document.getElementById('secret-gate');
  var form = document.getElementById('secret-gate-form');
  var input = document.getElementById('secret-gate-password');
  var message = document.getElementById('secret-gate-message');
  var cancelButton = document.getElementById('secret-gate-cancel');
  var submitButton = form ? form.querySelector('.secret-gate__submit') : null;

  if (!payloadElement || !gate || !form || !input || !message) return;

  var cryptoSupported = canUseSecretCrypto();
  var payload = null;
  if (cryptoSupported) {
    try {
      payload = JSON.parse(payloadElement.textContent);
    } catch (_error) {
      payload = null;
    }
  }

  var activeTrigger = null;
  var autoUnlockPromise = null;

  if (cryptoSupported && payload) {
    var savedPassword = loadSavedSecretPassword();
    if (savedPassword) {
      autoUnlockPromise = decryptSecretBlocks(payload, savedPassword).then(function (decryptedBlocks) {
        unlockSecretBlocks(decryptedBlocks);
      }).catch(function () {
        clearSavedSecretPassword();
      }).finally(function () {
        autoUnlockPromise = null;
      });
    }
  }

  function openModal(trigger) {
    activeTrigger = trigger || null;
    clearSecretGateMessage(message);

    if (!cryptoSupported) {
      showSecretGateMessage(message, 'This browser cannot decrypt protected content.');
    } else if (!payload) {
      showSecretGateMessage(message, 'This content payload is invalid.');
    }

    gate.hidden = false;
    gate.classList.add('secret-gate--open');
    body.classList.add('secret-modal-open');
    input.focus();
  }

  function closeModal() {
    gate.classList.remove('secret-gate--open');
    gate.hidden = true;
    body.classList.remove('secret-modal-open');
    input.value = '';
    clearSecretGateMessage(message);

    if (activeTrigger && typeof activeTrigger.focus === 'function') {
      activeTrigger.focus();
    }
    activeTrigger = null;
  }

  var blockElements = document.querySelectorAll('details.secret-block');
  blockElements.forEach(function (details) {
    var summary = details.querySelector('.secret-block__summary');
    if (summary) {
      summary.addEventListener('click', function (event) {
        if (details.dataset.secretUnlocked === 'true') return;

        event.preventDefault();
        if (autoUnlockPromise) {
          autoUnlockPromise.then(function () {
            if (details.dataset.secretUnlocked !== 'true') {
              openModal(summary);
            }
          });
          return;
        }

        openModal(summary);
      });
    }

    details.addEventListener('toggle', function () {
      if (details.open && details.dataset.secretUnlocked !== 'true') {
        details.open = false;
      }
    });
  });

  if (cancelButton) {
    cancelButton.addEventListener('click', closeModal);
  }

  gate.addEventListener('click', function (event) {
    if (event.target === gate) {
      closeModal();
    }
  });

  document.addEventListener('keydown', function (event) {
    if (event.key === 'Escape' && !gate.hidden) {
      closeModal();
    }
  });

  form.addEventListener('submit', async function (event) {
    event.preventDefault();
    if (!cryptoSupported || !payload) return;

    clearSecretGateMessage(message);
    if (submitButton) submitButton.disabled = true;

    try {
      var password = input.value;
      var decryptedBlocks = await decryptSecretBlocks(payload, password);
      saveSecretPassword(password);
      unlockSecretBlocks(decryptedBlocks);
      closeModal();
    } catch (_error) {
      showSecretGateMessage(message, 'Incorrect password.');
      input.select();
    } finally {
      if (submitButton) submitButton.disabled = false;
    }
  });
}

document.addEventListener('DOMContentLoaded', function () {
  initializeSecretGate();
  initializeSecretBlocks();
});
