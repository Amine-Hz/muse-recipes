// Worker Firefox profile prefs (user.js).
// Copy into each worker profile directory and restart Firefox for them to take effect.
// The main profile is untouched: these prefs are for worker profiles only.

// No disk cache: keeps the profile small and the disk from filling up.
user_pref("browser.cache.disk.enable", false);
// Small memory cache (64 MB).
user_pref("browser.cache.memory.capacity", 65536);
// Engine-level mute. This is the sound rule: a background browser opening a
// video must never make a sound. Muting the video is not enough.
user_pref("media.volume_scale", 0.0);
// Fewer content processes: less RAM per worker browser.
user_pref("dom.ipc.processCount", 2);
// Do not offer to generate passwords in worker profiles.
user_pref("signon.generation.enabled", false);
