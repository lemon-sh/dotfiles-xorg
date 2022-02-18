bindkey "^[[7~" beginning-of-line
bindkey "^[[8~" end-of-line
bindkey "^[^[[D" backward-word
bindkey "^[^[[C" forward-word

export PATH="$HOME/.local/bin:$PATH"

if [ "$(tty)" = "/dev/tty1" ]
then
  startx
else
  if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
    source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
  fi

  source "/home/lemon/antigen.zsh"
  antigen init ~/.antigenrc

  [[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh
fi
