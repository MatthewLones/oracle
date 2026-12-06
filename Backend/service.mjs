import { readFileSync } from 'node:fs';
import { timingSafeEqual } from 'node:crypto';

export const voices = ['ripple', 'pearl', 'vesper', 'halo', 'meridian', 'gleam', 'stone', 'willow'];
export const accents = ['Australian', 'British', 'North American', 'Irish'];
export const styles = ['Confident', 'Warm', 'Calm', 'Energetic'];

export function readConfiguration(file, environment = process.env) {
  let local = {};
  try {
    for (const line of readFileSync(file, 'utf8').split(/\r?\n/)) {
      const match = /^([A-Z_]+)=(.*)$/.exec(line);
      if (match) local[match[1]] = match[2].trim();
    }
  } catch (error) { if (error.code !== 'ENOENT') throw error; }
  return { ...local, ...Object.fromEntries(Object.entries(environment).filter(([key, value]) => key.startsWith('ORACLE_') || (['OPENAI_API_KEY', 'OPENROUTER_API_KEY'].includes(key) && value))) };
}

export function isAuthorized(header, token) {
  if (!token || typeof header !== 'string') return false;
  const actual = Buffer.from(header);
  const expected = Buffer.from(`Bearer ${token}`);
  return actual.length === expected.length && timingSafeEqual(actual, expected);
}

export function makeSession(settings, configuration) {
  const voice = voices.includes(settings.voice) ? settings.voice : 'ripple';
  const accent = accents.includes(settings.accent) ? settings.accent : 'Australian';
  const style = styles.includes(settings.speakingStyle) ? settings.speakingStyle : 'Confident';
  const role = configuration.ORACLE_ROLE_INSTRUCTIONS || '';
  const question = typeof settings.question === 'string' ? settings.question.trim().slice(0, 1000) : '';
  return {
    model: configuration.ORACLE_LIVE_MODEL || 'gpt-live-1.1',
    store: false,
    input: [{ role: 'developer', content: [{ type: 'input_text', text: 'Begin immediately in English with exactly: "Say your name." Then pause and listen. Do not add a greeting or use a presumed name. After their answer, ask one thoughtful question at a time. Do not wait for the caller to speak first.' }] }],
    instructions: [`Speak in ${accent} English with a ${style.toLowerCase()}, natural conversational style. Follow the caller's lead.`, role,
      question ? `The caller chose this reflection question: ${JSON.stringify(question)}. Help them reflect on it at their own pace.` : ''].filter(Boolean).join('\n'),
    audio: { format: { type: 'audio/pcm', rate: 24000 }, output: { voice } },
    delegation: {
      type: 'responses',
      responses: {
        model: configuration.ORACLE_REASONING_MODEL || 'gpt-6.2-astra',
        instructions: role || 'Respond to the current conversation. Be clear and concise.',
        tools: []
      }
    }
  };
}

export function isAudioAppend(event) {
  return event?.type === 'session.input_audio.append' && typeof event.audio === 'string'
    && event.audio.length > 0 && event.audio.length <= 131072
    && /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(event.audio)
    && Buffer.from(event.audio, 'base64').length % 2 === 0;
}
