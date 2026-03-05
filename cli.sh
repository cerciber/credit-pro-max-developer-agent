# Install Cursor Agent
install-cursor-agent() {
  chmod +x ./actions/install.sh
  ./actions/install.sh
}

# Make increment over directory (config name, directory name, prompt)
make-increment() {
  chmod +x ./actions/make.sh
  ./actions/make.sh "$@"
}

# New chat
new-chat() {
  chmod +x ./actions/new-chat.sh
  ./actions/new-chat.sh
}

# Ask question
ask() {
  chmod +x ./actions/ask.sh
  ./actions/ask.sh "$@"
}
