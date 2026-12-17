# Servidor de voz sintética (piper) para os vídeos de treinamento. Lê linhas JSON {"t": texto, "o": arquivo.wav} no stdin
# e responde uma linha {"d": duração em segundos}. uso: python fala.py <voz.onnx> [velocidade: 1.0 = normal; maior = mais devagar]
import sys, json, wave
import warnings; warnings.filterwarnings("ignore")
from piper import PiperVoice
try:
    from piper import SynthesisConfig
except Exception:
    SynthesisConfig = None
voz = PiperVoice.load(sys.argv[1])
cfg = SynthesisConfig(length_scale=float(sys.argv[2]) if len(sys.argv) > 2 else 1.0) if SynthesisConfig else None
print('pronto', flush=True)
for linha in sys.stdin:
    p = json.loads(linha)
    with wave.open(p['o'], 'wb') as w:
        voz.synthesize_wav(p['t'], w, syn_config=cfg) if cfg else voz.synthesize_wav(p['t'], w)
    with wave.open(p['o'], 'rb') as w:
        print(json.dumps({'d': w.getnframes() / w.getframerate()}), flush=True)
