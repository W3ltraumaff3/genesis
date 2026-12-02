const TOKEN_KEY = 'genesis.token';

/** Read a bearer token from the URL once, then remember it for this tab. */
export function authToken(): string | null {
  try {
    const fromUrl = new URLSearchParams(window.location.search).get('token');
    if (fromUrl) {
      window.sessionStorage.setItem(TOKEN_KEY, fromUrl);
      return fromUrl;
    }
    return window.sessionStorage.getItem(TOKEN_KEY);
  } catch {
    return null;
  }
}

export function authHeaders(): Record<string, string> {
  const token = authToken();
  return token ? { authorization: `Bearer ${token}` } : {};
}

export function authenticatedWebSocketUrl(path: string): string {
  const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  const token = authToken();
  const suffix = token ? `?token=${encodeURIComponent(token)}` : '';
  return `${protocol}//${window.location.host}${path}${suffix}`;
}
