// Each command box's Copy button puts its commands on the clipboard, one per
// line. Without this script, the boxes have no button.
const COPIED_FOR_MS = 2000;

for (const box of document.querySelectorAll(".command")) {
  const button = box.querySelector(".command__copy");
  const lines = [...box.querySelectorAll("code > span")];
  button.hidden = false;

  button.addEventListener("click", async () => {
    await navigator.clipboard.writeText(lines.map((line) => line.textContent).join("\n"));
    button.textContent = "Copied";
    setTimeout(() => (button.textContent = "Copy"), COPIED_FOR_MS);
  });
}
