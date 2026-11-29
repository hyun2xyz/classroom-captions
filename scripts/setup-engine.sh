#!/bin/bash
set -euo pipefail

runtime="${CAPTIONS_RUNTIME:-$HOME/Library/Application Support/Classroom Captions}"
whisper="$runtime/models/whisper-turbo"
translation="$runtime/models/m2m100"
base_packages=(mlx==0.32.5 mlx-whisper==0.4.3 ctranslate2==4.9.1 sentencepiece==0.2.3)

fetch() {
    local url="$1" destination="$2" digest="$3" temporary
    if [[ -f "$destination" ]] && printf '%s  %s\n' "$digest" "$destination" | shasum -a 256 -c --status; then
        return
    fi
    temporary=$(mktemp "$destination.XXXXXX")
    if curl --fail --location --retry 3 --silent --show-error "$url?download=true" -o "$temporary" &&
       printf '%s  %s\n' "$digest" "$temporary" | shasum -a 256 -c --status; then
        mv "$temporary" "$destination"
        printf 'Downloaded %s\n' "${destination##*/}"
    else
        rm -f "$temporary"
        printf 'Download or checksum failed for %s\n' "${destination##*/}" >&2
        return 1
    fi
}

install_python() {
    local environment="$1"
    shift
    if [[ ! -x "$environment/bin/python" ]]; then
        uv venv --python 3.12 "$environment"
    fi
    uv pip install --python "$environment/bin/python" "${base_packages[@]}" "$@"
}

if [[ "${1:-}" == '--hy-mt2' ]]; then
    if [[ ! -f "$whisper/weights.npz" || ! -f "$translation/model.bin" ]]; then
        printf 'Install the default offline engine before adding Hy-MT2.\n' >&2
        exit 1
    fi
    hy_mt2="$runtime/models/hy-mt2-1.8b-4bit"
    hy_url='https://huggingface.co/mlx-community/Hy-MT2-1.8B-4bit/resolve/e5c6fe56c7b3bc77fae5ae92db31f2178f1e6912'
    mkdir -p "$hy_mt2"
    fetch "$hy_url/model.safetensors" "$hy_mt2/model.safetensors" a9cecbc77050b86b2fa3df3a8941d34ed3585cdbcce07bd64b3da289d50537c6
    fetch "$hy_url/config.json" "$hy_mt2/config.json" 63180daf56cf2ca15223b358eae0bcb5252b7fd4bfa2b2882b36e82f4c410da8
    fetch "$hy_url/tokenizer.json" "$hy_mt2/tokenizer.json" b475bbef1b0b2fd57dcb865332b546475bd1ede2deb3bb91bafd0c047a8a530a
    fetch "$hy_url/tokenizer_config.json" "$hy_mt2/tokenizer_config.json" 9c8fad86305966b62964ad3f4b56d00fb3234141028a31710ca312ba3e417cd9
    fetch "$hy_url/chat_template.jinja" "$hy_mt2/chat_template.jinja" b7491ec0e9c869dfce20f2176758099bf248d979dd05530ede99deb21698acee
    fetch "$hy_url/generation_config.json" "$hy_mt2/generation_config.json" 0e28667f1cb4c7b880b9223b2d87978f88e79ed7ae037de1021f826c18d4ed6f
    fetch "$hy_url/LICENSE.txt" "$hy_mt2/LICENSE.txt" 1af3c6dc0c697277cbb6b68720787c1caa43a79c5626bf9f19cd8c00de9c8cd4
    install_python "$runtime/venv-hy-mt2" mlx-lm==0.32.2 transformers==5.24.1
    touch "$runtime/venv-hy-mt2/.ready"
    printf 'Hy-MT2 ready in %s\n' "$runtime"
    exit
fi

mkdir -p "$whisper" "$translation"
whisper_url='https://huggingface.co/mlx-community/whisper-large-v3-turbo-q4/resolve/660c343bbf4e52ac257f0b7d952e5388e6f93bef'
m2m_url='https://huggingface.co/VoragoStudios/gct-m2m100-418m-ct2/resolve/09bd1aceee8a638b4e102bded4dfb8dbf20af4bd'

(fetch "$whisper_url/weights.npz" "$whisper/weights.npz" 862bbc832b05f3f4ec19dd632b701d61a6d3f5c7906360a10d72a79870642a80 &&
 fetch "$whisper_url/config.json" "$whisper/config.json" 538e24557b8f9bc504700add5e7bbe32087c2353001ff563e64772ad4398671a) &
whisper_pid=$!

(fetch "$m2m_url/model.bin" "$translation/model.bin" a1826980fc5c037e69c7ac94fcb56c03001a66f380eb71863cc0a3879e71421b &&
 fetch "$m2m_url/config.json" "$translation/config.json" 72901fbd8abd89fb5cf4a388f26fc681f5c4c58a1e1a88b30b879f107270e7ee &&
 fetch "$m2m_url/shared_vocabulary.json" "$translation/shared_vocabulary.json" 18916ac68f9ac8fbd5250ca603dcb3861aac8672924d93a8dadc82eb3147f941 &&
 fetch "$m2m_url/sentencepiece.bpe.model" "$translation/sentencepiece.bpe.model" d8f7c76ed2a5e0822be39f0a4f95a55eb19c78f4593ce609e2edbc2aea4d380a) &
translation_pid=$!

install_python "$runtime/venv" &
python_pid=$!

status=0
for child_pid in "$whisper_pid" "$translation_pid" "$python_pid"; do
    wait "$child_pid" || status=1
done
if [[ "$status" != 0 ]]; then
    exit "$status"
fi

printf 'Offline engine ready in %s\n' "$runtime"
