if status is-interactive
    # Commands to run in interactive sessions can go here
    #    set current_tty (tty)

    #    if string match -rq '^/dev/ttyv[0-9]+$'--$current_tty
    #	    exec /bin/sh -l
    #    end
end
if string match -rq '/dev/ttyv[0-7]+$' (tty)
	exec /bin/sh -l
end
# (layout now in ~/.config/fastfetch/config.jsonc) alias fastfetch="fastfetch --logo freebsd_small --structure Title:Separator:OS:Host:Kernel:Uptime:Packages:Shell:WM:CPU:GPU:Memory:Battery:PowerAdapter:Break:Colors"
alias t="tree"
function fish_greeting
	#cat ~/.config/fish/welcome
	cat ~/.config/fish/welcome2
	#cat ~/.config/fish/hello
end
