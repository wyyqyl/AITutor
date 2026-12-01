(() => {
  let active;

  async function available(locale) {
    const Recognition = window.SpeechRecognition;
    if (typeof Recognition?.available !== 'function') return false;
    try {
      return await Recognition.available({ langs: [locale], processLocally: true }) === 'available';
    } catch (_) {
      return false;
    }
  }

  async function listen(locale, duration) {
    // Availability is checked before reserving the server turn. Start synchronously
    // here so cancellation cannot race a pending language-pack query.
    if (active || typeof window.SpeechRecognition !== 'function') return '';
    const recognition = new window.SpeechRecognition();
    if (!('processLocally' in recognition)) return '';
    recognition.processLocally = true;
    recognition.lang = locale;
    recognition.continuous = false;
    recognition.interimResults = false;
    return new Promise((resolve) => {
      let transcript = '';
      let timer;
      const finish = () => {
        clearTimeout(timer);
        recognition.onend = recognition.onerror = recognition.onresult = null;
        if (active?.recognition === recognition) active = undefined;
        resolve(transcript);
      };
      const cancel = () => {
        transcript = '';
        try { recognition.abort(); } finally { finish(); }
      };
      active = { recognition, cancel };
      recognition.onresult = (event) => { transcript = event.results[0][0].transcript; };
      recognition.onend = finish;
      recognition.onerror = finish;
      timer = setTimeout(cancel, Math.min(10000, Math.max(1, duration)));
      try { recognition.start(); } catch (_) { finish(); }
    });
  }

  function speak(text, locale) {
    if (!window.speechSynthesis) return false;
    const voice = speechSynthesis.getVoices().find((v) => v.localService && v.lang.toLowerCase() === locale.toLowerCase());
    if (!voice) return false;
    const sentence = new SpeechSynthesisUtterance(text);
    sentence.voice = voice;
    sentence.lang = locale;
    speechSynthesis.cancel();
    speechSynthesis.speak(sentence);
    return true;
  }

  window.aiTutorSpeech = {
    available, listen, speak,
    stop: () => active?.recognition.stop(),
    cancel: () => active?.cancel(),
    stopSpeaking: () => window.speechSynthesis?.cancel(),
  };
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      active?.cancel();
      window.speechSynthesis?.cancel();
    }
  });
})();
