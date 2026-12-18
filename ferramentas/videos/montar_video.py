#!/usr/bin/env python3
"""Monta os vídeos de treinamento a partir da gravação do roteiro (requisicao-roteiro.cjs em modo video).

uso: python3 montar_video.py <pasta video-bruto> <pasta de saída>

Lê marcas.json (tempo de cada fala, trechos a cortar = telas carregando, cenas, cartões de abertura) e gera:
  - Treinamento-completo.mp4  (abertura + todas as cenas + encerramento)
  - um vídeo curto por pessoa (abertura própria + só as cenas dela + encerramento)
Legenda e cursor já estão na gravação; aqui entram os cortes e a voz. Precisa: ffmpeg e numpy.
"""
import json, os, subprocess, sys, wave
import numpy as np

BRUTO, SAIDA = sys.argv[1], sys.argv[2]
os.makedirs(SAIDA, exist_ok=True)
M = json.load(open(os.path.join(BRUTO, 'marcas.json'), encoding='utf-8'))
TMP = os.path.join(SAIDA, '_tmp'); os.makedirs(TMP, exist_ok=True)
TAXA = 22050
NOMES = {'juliano': 'Treinamento-PCP-Juliano', 'carlos': 'Treinamento-Almoxarifado-Carlos', 'ivan': 'Treinamento-Comprador-Ivan'}


def ff(*a):
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', *a], check=True)


def duracao(arq):
    r = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'default=nw=1:nk=1', arq], capture_output=True, text=True)
    return float(r.stdout.strip())


def ler_wav(arq):
    with wave.open(arq, 'rb') as w:
        assert w.getframerate() == TAXA and w.getnchannels() == 1
        return np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32)


# ---- 1) trechos que ficam: tudo menos os cortes (telas carregando) e o que vem antes da 1ª cena ----
total = duracao(M['video'])
cortes = sorted([[0, M['cenas'][0]['ini']]] + M['cortes'])
manter, pos = [], 0.0
for a, b in cortes:
    if a > pos + 0.05: manter.append([pos, a])
    pos = max(pos, b)
fim_util = max(c['fim'] or total for c in M['cenas'])
if fim_util > pos + 0.05: manter.append([pos, min(fim_util + 1.0, total)])


def novo_tempo(t):
    """tempo na gravação → tempo no vídeo sem os cortes"""
    acc = 0.0
    for a, b in manter:
        if t < a: return acc
        if t <= b: return acc + (t - a)
        acc += b - a
    return acc


DUR = sum(b - a for a, b in manter)

# ---- 2) vídeo principal sem os cortes ----
partes = ''.join(f'[0:v]trim={a:.3f}:{b:.3f},setpts=PTS-STARTPTS[v{i}];' for i, (a, b) in enumerate(manter))
partes += ''.join(f'[v{i}]' for i in range(len(manter))) + f'concat=n={len(manter)}:v=1:a=0,fps=25,format=yuv420p[v]'
principal_v = os.path.join(TMP, 'principal-v.mp4')
ff('-i', M['video'], '-filter_complex', partes, '-map', '[v]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '24', principal_v)

# ---- 3) voz: cada fala no seu tempo ----
audio = np.zeros(int((DUR + 2) * TAXA), dtype=np.float32)
for p in M['passos']:
    s = ler_wav(p['arq']); i = int(novo_tempo(p['t']) * TAXA)
    audio[i:i + len(s)] += s[:max(0, len(audio) - i)]
principal_a = os.path.join(TMP, 'principal-a.wav')
with wave.open(principal_a, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(TAXA); w.writeframes(np.clip(audio, -32768, 32767).astype(np.int16).tobytes())
principal = os.path.join(TMP, 'principal.mp4')
ff('-i', principal_v, '-i', principal_a, '-map', '0:v', '-map', '1:a', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '96k', '-ar', '44100', '-ac', '1', '-t', f'{DUR:.3f}', principal)

# ---- 4) cartões de abertura/encerramento (imagem + fala) ----
def clipe_cartao(id_):
    c = M['cartoes'][id_]; saida = os.path.join(TMP, f'cartao-{id_}.mp4')
    ff('-loop', '1', '-framerate', '25', '-i', c['png'], '-i', c['arq'], '-af', 'adelay=500|500,apad', '-t', f"{c['d'] + 1.6:.2f}",
       '-c:v', 'libx264', '-tune', 'stillimage', '-pix_fmt', 'yuv420p', '-crf', '24', '-c:a', 'aac', '-b:a', '96k', '-ar', '44100', '-ac', '1', saida)
    return saida


def trecho(a, b, n):
    saida = os.path.join(TMP, f'trecho-{n}.mp4')
    ff('-ss', f'{a:.3f}', '-i', principal, '-t', f'{b - a:.3f}', '-c:v', 'libx264', '-preset', 'medium', '-crf', '24', '-c:a', 'aac', '-b:a', '96k', '-ar', '44100', '-ac', '1', saida)
    return saida


def juntar(arqs, saida):
    entradas = sum([['-i', a] for a in arqs], [])
    f = ''.join(f'[{i}:v][{i}:a]' for i in range(len(arqs))) + f'concat=n={len(arqs)}:v=1:a=1[v][a]'
    ff(*entradas, '-filter_complex', f, '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '25',
       '-c:a', 'aac', '-b:a', '96k', '-movflags', '+faststart', saida)
    print('pronto:', saida, f'{duracao(saida) / 60:.1f} min', f'{os.path.getsize(saida) / 1e6:.1f} MB')


fim = clipe_cartao('fim')
juntar([clipe_cartao('completo'), principal, fim], os.path.join(SAIDA, 'Treinamento-completo-requisicao.mp4'))
cenas = {c['id']: c for c in M['cenas']}
for quem, ids in M['curtos'].items():
    pedacos = [trecho(novo_tempo(cenas[i]['ini']), novo_tempo(cenas[i]['fim']), f'{quem}-{i}') for i in ids]
    juntar([clipe_cartao(quem), *pedacos, fim], os.path.join(SAIDA, f'{NOMES.get(quem, quem)}.mp4'))

# legenda em texto (para quem quiser ler ou traduzir), no tempo do vídeo completo
ini = M['cartoes']['completo']['d'] + 1.6
def hms(t): return f'{int(t // 3600):02d}:{int(t % 3600 // 60):02d}:{int(t % 60):02d},{int(t * 1000 % 1000):03d}'
with open(os.path.join(SAIDA, 'Treinamento-completo-requisicao.srt'), 'w', encoding='utf-8') as f:
    for n, p in enumerate(M['passos'], 1):
        a = ini + novo_tempo(p['t']); f.write(f"{n}\n{hms(a)} --> {hms(a + p['d'])}\n{p['leg']}\n\n")
