/*
	BASS_FFMPEG 2.4 C/C++ header file

	bass-ffmpeg: BASS 2.4 add-on - all-format audio playback (incl. the audio
	track of video files) via a static FFmpeg. https://github.com/one808/bass-ffmpeg

	The add-on works through the BASS plugin system (BASS_PluginLoad), or the
	dedicated stream creation functions below can be used directly.
*/

#ifndef BASS_FFMPEG_H
#define BASS_FFMPEG_H

#include "bass.h"

#if BASSVERSION!=0x204
#error conflicting BASS and BASS_FFMPEG versions
#endif

#ifdef __cplusplus
extern "C" {
#endif

#ifndef BASS_FFMPEGDEF
#define BASS_FFMPEGDEF(f) WINAPI f
#endif

// BASS_CHANNELINFO types
// CTYPE range 0x1f500-0x1f5ff allocated by Un4seen Developments
#define BASS_CTYPE_STREAM_FFMPEG		0x1f500
#define BASS_CTYPE_STREAM_FFMPEG_VIDEO	0x1f501

HSTREAM BASS_FFMPEGDEF(BASS_FFMPEG_StreamCreateFile)(DWORD filetype, const void *file, QWORD offset, QWORD length, DWORD flags);
HSTREAM BASS_FFMPEGDEF(BASS_FFMPEG_StreamCreateURL)(const char *url, DWORD offset, DWORD flags, DOWNLOADPROC *proc, void *user);
HSTREAM BASS_FFMPEGDEF(BASS_FFMPEG_StreamCreateFileUser)(DWORD system, DWORD flags, const BASS_FILEPROCS *procs, void *user);

#ifdef __cplusplus
}

#ifdef _WIN32
static inline HSTREAM BASS_FFMPEG_StreamCreateFile(DWORD filetype, const WCHAR *file, QWORD offset, QWORD length, DWORD flags)
{
	return BASS_FFMPEG_StreamCreateFile(filetype, (const void*)file, offset, length, flags|BASS_UNICODE);
}

static inline HSTREAM BASS_FFMPEG_StreamCreateURL(const WCHAR *url, DWORD offset, DWORD flags, DOWNLOADPROC *proc, void *user)
{
	return BASS_FFMPEG_StreamCreateURL((const char*)url, offset, flags|BASS_UNICODE, proc, user);
}
#endif
#endif

#endif
