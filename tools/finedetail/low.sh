#!/bin/bash
S=/tmp/finedetail/clips; i=$1; f="$2"; set=$3; o=$S/$4
n="noise=alls=5:allf=t"; U="3840:2160"; C="crop=1920:1080"; V=(up720bic up720sharp up720bil up720noise up576 up480)
fc="[0:v]crop=3840:2160,format=yuv420p,split=6[a][b][c][d][e][f];[a]scale=1280:720:flags=area,$n,scale=$U:flags=bicubic,$C[up720bic];[b]scale=1280:720:flags=lanczos,scale=$U:flags=lanczos,unsharp=5:5:0.8,$C[up720sharp];[c]scale=1280:720:flags=area,scale=$U:flags=bilinear,$C[up720bil];[d]scale=1280:720:flags=lanczos,scale=$U:flags=spline,$n,$C[up720noise];[e]scale=1024:576:flags=lanczos,scale=$U:flags=bicubic,$C[up576];[f]scale=854:480:flags=lanczos,scale=$U:flags=bicubic,$C[up480]"
for q in 20 27; do a=(); for v in ${V[@]}; do a+=(-map "[$v]" -frames:v 1 -c:v libx265 -preset superfast -x265-params "log-level=none:pools=none:frame-threads=1:crf=$q" -f hevc "$o/$set-$i-$v-$q.hevc"); done
ffmpeg -v error -nostdin -y -i "$f" -filter_complex "$fc" "${a[@]}" 2>/dev/null
for v in ${V[@]}; do ffmpeg -v error -nostdin -y -i $o/$set-$i-$v-$q.hevc -pix_fmt gray -f rawvideo $o/$set-$i-$v-$q.y 2>/dev/null; rm -f $o/$set-$i-$v-$q.hevc; done; done
