# uso: venv/bin/python transcrever.py <vídeo ou áudio> [saída.txt]  → lista "início-fim: texto" (segundos e mm:ss)
import sys, subprocess, numpy as np
from faster_whisper import WhisperModel
arq = sys.argv[1]
pcm = subprocess.run(['ffmpeg', '-loglevel', 'error', '-i', arq, '-ac', '1', '-ar', '16000', '-f', 'f32le', '-'], capture_output=True, check=True).stdout
audio = np.frombuffer(pcm, dtype=np.float32)
m = WhisperModel('small', device='cpu', compute_type='int8', download_root=__import__("os").environ.get("MODELOS", "/tmp/artas-modelos"))
segs, info = m.transcribe(audio, language='pt', vad_filter=True, word_timestamps=True)
mmss = lambda s: f'{int(s // 60)}:{s % 60:04.1f}'
linhas = [f'{mmss(s.start)}–{mmss(s.end)} ({s.start:.2f}-{s.end:.2f}): {s.text.strip()}' for s in segs]
out = '\n'.join(linhas); print(out)
if len(sys.argv) > 2: open(sys.argv[2], 'w').write(out + '\n')
print(f'-- duração {mmss(len(audio) / 16000)}', file=sys.stderr)
