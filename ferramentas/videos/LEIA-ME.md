# Edição dos vídeos do dono (explicação das telas)

O dono grava o vídeo e manda na conversa; o Claude transcreve, propõe os cortes e edita (ffmpeg já vem no ambiente).

## Preparar (uma vez por sessão; o ambiente do Claude Code já libera o huggingface.co desde 17/12/2026)
```bash
python3 -m venv /tmp/artas-venv && /tmp/artas-venv/bin/pip install -q faster-whisper
HF_HUB_DISABLE_XET=1 MODELOS=/tmp/artas-modelos /tmp/artas-venv/bin/python -c "from faster_whisper import WhisperModel; WhisperModel('small', device='cpu', compute_type='int8', download_root='/tmp/artas-modelos')"
```
(o modelo "small" tem ~460 MB; fica fora do repositório)

## Transcrever
```bash
MODELOS=/tmp/artas-modelos HF_HUB_OFFLINE=1 /tmp/artas-venv/bin/python ferramentas/videos/transcrever.py <vídeo> <saída.txt>
```
Sai uma linha por frase com início–fim (mm:ss e segundos). O áudio é lido pelo ffmpeg (evita o erro de versão do `av`).

## Editar (ffmpeg)
- Cortes: lista de trechos a MANTER → `-filter_complex` com `trim/atrim` + `concat`, ou cortar em pedaços e juntar.
- Silêncios: `silencedetect=noise=-35dB:d=0.8` para achar as pausas.
- WhatsApp: `-c:v libx264 -crf 28 -preset veryfast -vf scale=-2:720 -c:a aac -b:a 96k`.
- Conferir os cortes por quadros (`-ss <tempo> -frames:v 1`) antes de entregar.
Vídeos e transcrições NÃO vão para o repositório (público): ficam só no rascunho do Claude e com o dono.

## Vídeos de TREINAMENTO (o Claude grava as telas, com legenda e voz sintética)
Voz aprovada pelo dono em 17/12/2026: **piper**, voz `pt_BR-faber-medium` (masculina, português do Brasil).
```bash
/tmp/artas-venv/bin/pip install -q piper-tts numpy
mkdir -p /tmp/artas-vozes && cd /tmp/artas-vozes && for e in onnx onnx.json; do
  curl -sLO "https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/faber/medium/pt_BR-faber-medium.$e"; done
```
- `fala.py`: transforma cada frase em áudio (usado pelo roteiro durante a gravação; "kg" é falado "quilos").
- `montar_video.py`: corta as telas carregando, encaixa cada fala no seu tempo, põe os cartões de abertura e
  encerramento e gera o completo + um curto por pessoa (+ legenda `.srt`).
- O roteiro do treinamento da requisição fica em `ferramentas/manuais/requisicao-roteiro.cjs` (o mesmo dos manuais):
  `VIDEO=1 PIPER_PY=/tmp/artas-venv/bin/python PIPER_VOZ=/tmp/artas-vozes/pt_BR-faber-medium.onnx bash ferramentas/manuais/gerar_manuais.sh <saída> "PCP,Almox,Comprador"`
- Cada passo: legenda + fala + ação ao mesmo tempo; o passo seguinte só começa quando a fala termina.
