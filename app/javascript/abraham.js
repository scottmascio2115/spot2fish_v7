// Runtime for the Abraham onboarding-tour gem, delivered through esbuild.
//
// The gem ships a Sprockets/Turbolinks runtime (`//= require abraham`), but this
// app bundles JS with esbuild and navigates with Turbo, so we provide the runtime
// here instead. It must expose the `Shepherd`, `Cookies`, and `Abraham` globals the
// gem's inline `abraham_tour` <script> blocks reference, and start tours on Turbo
// events rather than Turbolinks ones.
//
// This file is built to app/assets/builds/abraham.js and loaded *without* defer,
// ahead of the deferred application bundle, so these globals exist before the
// body-end tour scripts execute during page parse.

import Shepherd from "shepherd.js";
import Cookies from "js-cookie";

window.Shepherd = Shepherd;
window.Cookies = Cookies;

const Abraham = {
  tours: {},
  incompleteTours: [],

  // Manually start a named tour (used by `trigger: manual` tours).
  startTour(tourName) {
    if (!Shepherd.activeTour) {
      Abraham.tours[tourName].start();
    }
  },

  // Auto-start the first not-yet-completed tour registered for this page.
  startNextIncompleteTour() {
    if (Shepherd.activeTour) return;
    if (Abraham.incompleteTours.length) {
      Abraham.tours[Abraham.incompleteTours[0]].checkAndStart();
    }
  },
};

window.Abraham = Abraham;

// Tear down any visible tour and reset registry before Turbo caches the page,
// so a cached page never restores a half-open Shepherd dialog.
function teardownTours() {
  document.querySelectorAll(".shepherd-element").forEach((el) => el.remove());
  Abraham.tours = {};
  Abraham.incompleteTours = [];
}

document.addEventListener("DOMContentLoaded", Abraham.startNextIncompleteTour);
document.addEventListener("turbo:load", Abraham.startNextIncompleteTour);
document.addEventListener("turbo:before-cache", teardownTours);
