(function () {
  const result = window.__expressHubReadV1;
  if (!result || !result.done) return '';
  delete window.__expressHubReadV1;
  if (['login_required','captcha','network'].includes(result.failure)) return result.failure;
  const profile = result.profile || {};
  const validNick = /^[\u3400-\u9fffA-Za-z0-9_.*-]\*{3}[\u3400-\u9fffA-Za-z0-9_.*-]?$/.test(profile.nick || '');
  return JSON.stringify({verified:result.verified === true,rows:result.rows.slice(0,200),
    maskedNick:validNick ? profile.nick : '',boundTail:/^\d{4}$/.test(profile.tail || '') ? profile.tail : ''});
})()
