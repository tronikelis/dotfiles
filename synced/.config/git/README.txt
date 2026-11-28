Example git config to bootstrap new machines

[include]
	path = public.config

[includeIf "hasconfig:remote.*.url:**/*@github.com*/**"]
    path = github.config
[includeIf "hasconfig:remote.*.url:**/github.com*/**"]
    path = github.config
[includeIf "hasconfig:remote.*.url:**/*git@github.com:*/**"]
    path = github.config

[user]
	email = 
	name = 
[gpg "ssh"]
	program = ~/.config/git/scripts/ssh_program.sh
	allowedSignersFile = ~/.config/git/allowed_signers
[gpg]
	format = ssh
