if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

source "/home/lemon/antigen.zsh"
antigen init ~/.antigenrc
#alias ssh='TERM=xterm-256color ssh'

[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

alias l="exa --icons -glhb"
alias ls="l"
alias lse="l -aa"
alias lst="l -aTL"
alias fixpicom="pkill picom;sleep 0.1;picom --config ~/.config/picom.conf -b"
