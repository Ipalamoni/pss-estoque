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
