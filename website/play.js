// A play button over the reel's poster plays it once with sound, then brings
// the poster back. Without this script, the video keeps its own controls.
const player = document.querySelector(".player");
const video = player.querySelector("video");
const button = player.querySelector(".player__play");

video.controls = false;
button.hidden = false;

button.addEventListener("click", () => {
  button.hidden = true;
  video.play();
});

video.addEventListener("ended", () => {
  video.load();
  button.hidden = false;
});
