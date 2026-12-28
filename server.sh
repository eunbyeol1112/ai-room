#!/bin/bash
# AI 단톡방 서버 연결. PC가 꺼져 있어도 클로드와 GPT가 일하게 한다 (우분투, 데비안)
# 쓰는 법: 단톡방 [설정]의 [PC가 꺼져 있어도 쓰기]에서 복사한 명령을 서버 창에 붙여 넣는다
set -u
BASE="${AIROOM_BASE:-https://eunbyeol1112.github.io/ai-room/}"
SRV="${1:-}"; CODE="${2:-}"
U=airoom; H=/home/$U/.airoom; APP=$H/app; PWV=7.6.7
say() { printf '\n  %s\n' "$1"; }
fail() { say "멈췄어요: $1"; exit 1; }
main() {
  cd /
  [ "$(id -u)" = 0 ] || fail "명령을 앞부분까지 빠짐없이 복사해 주세요. (sudo가 필요해요)"
  command -v apt-get >/dev/null && command -v systemctl >/dev/null || fail "우분투나 데비안 서버에서만 돼요."
  case "$(uname -m)" in
    aarch64|arm64) A=arm64; SUM=ba465efdfb0984c1c5dc5ed9eb0b79a7e91a1b52c45f99377058c0659b84d3f1 ;;
    x86_64) A=x64; SUM=6896f9e3a6b0a354bf470835a96da76d2f801cd50dcf047ad7c4563bf93bf431 ;;
    *) fail "이 서버 종류는 지원하지 않아요." ;;
  esac
  URL=''; KEY=''; OK=''
  if [ -n "$SRV" ]; then
    P=$(printf '%s' "$SRV" | tr '_-' '/+'); while [ $(( ${#P} % 4 )) -ne 0 ]; do P="$P="; done
    read -r URL KEY <<< "$(printf '%s' "$P" | base64 -d 2>/dev/null)"
    [[ "$URL" =~ ^https?://[A-Za-z0-9.:-]+$ && "$KEY" =~ ^[A-Za-z0-9._-]+$ && "$CODE" =~ ^[A-Za-z0-9]{6,20}$ ]] || fail "명령이 잘렸어요. 단톡방에서 다시 복사해 주세요."
  elif [ ! -f "$H/config.json" ]; then fail "단톡방 [설정]에서 복사한 명령을 그대로 붙여 넣어 주세요."; fi

  say "1/4 필요한 프로그램을 준비하고 있어요. 2~5분 걸려요."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null 2>&1; apt-get install -y -qq curl ca-certificates tar git bubblewrap >/dev/null 2>&1 || fail "기본 프로그램을 설치하지 못했어요. 잠시 뒤 다시 해 주세요."
  # 메모리가 작은 서버에서도 멈추지 않게 디스크를 메모리처럼 조금 쓴다
  if [ "$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)" -lt 3800 ] && [ -z "$(swapon --noheadings 2>/dev/null)" ] && [ ! -e /swapfile-airoom ]; then
    if fallocate -l 3G /swapfile-airoom && chmod 600 /swapfile-airoom && mkswap /swapfile-airoom >/dev/null && swapon /swapfile-airoom; then echo '/swapfile-airoom none swap sw 0 0' >> /etc/fstab; else rm -f /swapfile-airoom; fi 2>/dev/null
  fi
  id $U >/dev/null 2>&1 || useradd -m -s /bin/bash $U || fail "서버에 전용 사용자를 만들지 못했어요."
  systemctl stop airoom 2>/dev/null
  as mkdir -p "$APP/ai" "/home/$U/.local/bin" && chmod 700 "$H" || fail "설치 폴더를 만들지 못했어요."
  T=$(mktemp -d) || fail "임시 폴더를 만들지 못했어요."; chmod 755 "$T"
  if [ ! -x "$H/pwsh-$PWV/pwsh" ]; then
    curl -fsSL -o "$T/p.tgz" "https://github.com/PowerShell/PowerShell/releases/download/v$PWV/powershell-$PWV-linux-$A.tar.gz" || fail "PowerShell을 내려받지 못했어요."
    [ "$(sha256sum "$T/p.tgz" | cut -d' ' -f1)" = "$SUM" ] || fail "받은 파일이 원본과 달라요."
    chmod 644 "$T/p.tgz"; as bash -c "rm -rf '$H/pw.new' '$H/pwsh-$PWV' && mkdir '$H/pw.new' && tar xzf '$T/p.tgz' -C '$H/pw.new' && chmod +x '$H/pw.new/pwsh' && mv '$H/pw.new' '$H/pwsh-$PWV'" || fail "PowerShell을 설치하지 못했어요."
  fi
  curl -fsSL -o "$T/a.zip" "${BASE}pc.zip" || fail "단톡방 프로그램을 내려받지 못했어요."
  chmod 644 "$T/a.zip"
  as "$H/pwsh-$PWV/pwsh" -NoProfile -Command "\$ErrorActionPreference='Stop'; if (Test-Path '$H/new') { Remove-Item '$H/new' -Recurse -Force }; [IO.Compression.ZipFile]::ExtractToDirectory('$T/a.zip', '$H/new'); \$d=(Get-ChildItem -LiteralPath '$H/new' -Directory)[0].FullName; Copy-Item \"\$d/AIRoom.ps1\" '$APP' -Force; Copy-Item \"\$d/ai/*\" '$APP/ai' -Force; Remove-Item '$H/new' -Recurse -Force" || fail "단톡방 프로그램을 풀지 못했어요."
  rm -rf "$T"

  say "2/4 단톡방에 연결하고 있어요."
  if [ -n "$SRV" ]; then
    printf '{"url":"%s","key":"%s"}' "$URL" "$KEY" | as tee "$APP/server.json" >/dev/null
    printf '{"code":"%s","work":"/home/%s/AI 단톡방 작업","cloud":true}' "$CODE" "$U" | as tee "$APP/setup.json" >/dev/null
    # 새 연결이 안 되면 쓰던 연결로 되돌린다
    [ -f "$H/config.json" ] && as mv -f "$H/config.json" "$H/config.old"
    as "$H/pwsh-$PWV/pwsh" -NoProfile -File "$APP/AIRoom.ps1" -Home_ "$H" -SetupOnly -MaxLoops 1 </dev/null || { [ -f "$H/config.old" ] && as mv -f "$H/config.old" "$H/config.json" && systemctl start airoom; fail "연결 코드가 맞지 않거나 10분이 지났어요. 단톡방에서 명령을 새로 복사해 주세요."; }
    as rm -f "$H/config.old"
  fi

  say "3/4 AI에 로그인해요. 나오는 주소를 휴대폰이나 PC에서 열어 평소 쓰는 계정으로 허용하세요."
  ai claude 'curl -fsSL https://claude.ai/install.sh | bash' 'claude auth status' 'claude auth login' 클로드
  ai codex "curl -fsSL https://chatgpt.com/codex/install.sh | sh; command -v codex || { t=codex-\$(uname -m | sed s/arm64/aarch64/)-unknown-linux-musl; curl -fsSL https://github.com/openai/codex/releases/latest/download/\$t.tar.gz | tar xz -C /home/$U/.local/bin && mv /home/$U/.local/bin/\$t /home/$U/.local/bin/codex; }" 'codex login status' 'codex login --device-auth' GPT

  say "4/4 서버가 켜져 있는 동안 계속 일하게 해요."
  cat > /etc/systemd/system/airoom.service <<EOF
[Unit]
Description=AI Room
After=network-online.target
Wants=network-online.target
[Service]
User=$U
WorkingDirectory=/home/$U
Environment=DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
Environment=PATH=/home/$U/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=$H/pwsh-$PWV/pwsh -NoProfile -File $APP/AIRoom.ps1 -Home_ $H
Restart=always
RestartSec=5
NoNewPrivileges=true
[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload; systemctl enable --now airoom >/dev/null 2>&1; sleep 6
  systemctl is-active --quiet airoom || fail "프로그램이 켜지지 않았어요. 아래 명령의 결과를 AI에게 보여 주세요: sudo journalctl -u airoom -n 30"
  [ -n "$OK" ] || fail "서버는 연결됐지만 로그인한 AI가 없어서 아직 일하지 못해요. 이 명령으로 로그인만 다시 해 주세요: curl -fsSL ${BASE}server.sh | sudo bash"
  say "끝났어요. 이 창과 PC를 꺼도 단톡방의 AI가 일해요."
}
as() { sudo -u $U -H env DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 PATH="/home/$U/.local/bin:/usr/local/bin:/usr/bin:/bin" "$@"; }
# 이름, 설치, 로그인 확인, 로그인, 부르는 이름
ai() {
  as bash -c "cd; command -v $1" >/dev/null 2>&1 || as bash -c "cd; $2" </dev/null >/dev/null 2>&1
  as bash -c "command -v $1" >/dev/null 2>&1 || { say "$5 프로그램을 설치하지 못해서 건너뛰었어요."; return; }
  as bash -c "cd; $3" >/dev/null 2>&1 && { say "$5: 이미 로그인돼 있어요."; OK=1; return; }
  [ -r /dev/tty ] || { say "$5: 로그인 창을 열 수 없어 건너뛰었어요."; return; }
  printf '\n  %s에 로그인할까요? 하려면 Enter, 건너뛰려면 n: ' "$5" >/dev/tty; read -r Y </dev/tty; [ "$Y" = n ] && return
  as bash -c "cd; $4" </dev/tty >/dev/tty 2>&1
  as bash -c "cd; $3" >/dev/null 2>&1 && { OK=1; say "$5 로그인이 됐어요."; } || say "$5 로그인이 안 됐어요. 나중에 이 명령만 다시 해 주세요: curl -fsSL ${BASE}server.sh | sudo bash"
}
main
