// Entry point for the build script in your package.json
import "@hotwired/turbo-rails"
import "./controllers"
import "./material"

// Admin dashboard charts. Chartkick reads the JSON payloads emitted by the
// chartkick gem's view helpers and (re)renders them on turbo:load, so admin
// charts survive Turbo navigations without extra wiring.
import Chartkick from "chartkick"
import { Chart } from "chart.js/auto"
Chartkick.use(Chart)
window.Chartkick = Chartkick

document.addEventListener('turbo:click', () => {
  const spinner = document.getElementById('spinner');
  if (spinner) spinner.classList.add('show');
});

document.addEventListener('turbo:before-fetch-request', () => {
  const spinner = document.getElementById('spinner');
  if (spinner) spinner.classList.add('show');
});

document.addEventListener('turbo:before-fetch-response', () => {
  const spinner = document.getElementById('spinner');
  if (spinner) spinner.classList.remove('show');
});

document.addEventListener('turbo:load', () => {
  const spinner = document.getElementById('spinner');
  if (spinner) spinner.classList.remove('show');
});

function setCoordinateField(id, value) {
  const field = document.getElementById(id);
  if (!field) return;
  field.value = value;
  // Restart the pulse animation so repeated map clicks flash every time
  field.classList.remove('m3-pulse');
  void field.offsetWidth;
  field.classList.add('m3-pulse');
}

// Shared map state, declared at module scope (esbuild bundles this file as a
// strict IIFE, so these must be explicit rather than implicit globals).
let map, previousMarker;

function initMap() {
  const mapElement = document.getElementById('map');
  // Google's async loader calls this once the API is ready; bail out unless the
  // map container is on the page (it only renders on the New/Edit spot pages).
  if (!mapElement || typeof google === 'undefined' || !google.maps) return;
  // Guard against re-initializing the same element (callback + turbo:load +
  // turbo:frame-load can all fire). A fresh frame load brings a fresh element
  // without this flag, so the map still re-inits after Turbo navigations.
  if (mapElement.dataset.mapInitialized === 'true') return;
  mapElement.dataset.mapInitialized = 'true';

  var myLatLng = {lat: 26.709552148360842, lng: -82.26318349312675};

  map = new google.maps.Map(mapElement, {
    center: myLatLng,
    zoom: 10,
    mapTypeId: 'hybrid'
  });

  previousMarker = new google.maps.Marker({
    position: myLatLng,
    map: map
  });

  setCoordinateField('spot_lat', myLatLng.lat);
  setCoordinateField('spot_long', myLatLng.lng);

  map.addListener('click', function(e) {
    placeMarker(e.latLng, map);
  });

  function placeMarker(position, map) {
    if (previousMarker) {
      previousMarker.setMap(null);
    }
    previousMarker = new google.maps.Marker({
      animation: google.maps.Animation.DROP,
      position: position,
      map: map
    });
    map.panTo(position);
    setCoordinateField('spot_lat', position.lat());
    setCoordinateField('spot_long', position.lng());
  }

  // Add Places Autocomplete
  const input = document.getElementById('pac-input');
  const autocomplete = new google.maps.places.Autocomplete(input);
  autocomplete.bindTo('bounds', map);

  autocomplete.addListener('place_changed', function() {
    const place = autocomplete.getPlace();
    if (!place.geometry || !place.geometry.location) {
      console.log("No details available for input: '" + place.name + "'");
      return;
    }

    // Move map to the searched location
    map.setCenter(place.geometry.location);
    map.setZoom(15);

    placeMarker(place.geometry.location, map);
  });
};

// Expose initMap so the Google Maps async loader (&callback=initMap) can invoke
// it once the API has finished loading on a full page load.
window.initMap = initMap;

// Initialize the map whenever #map appears and the Google API is already loaded.
// initMap() itself no-ops if #map is absent or already initialized.
function initMapIfNeeded() {
  if (typeof google !== 'undefined' && google.maps) initMap();
}

// Cover every way the #map container can appear:
//  - first full page load -> Google's &callback=initMap fires
//  - Turbo full-page navigation -> turbo:load
//  - Turbo frame navigation (e.g. "New Spot" loads the form into the
//    new_spot frame on the spots index) -> turbo:frame-load
document.addEventListener('turbo:load', initMapIfNeeded);
document.addEventListener('turbo:frame-load', initMapIfNeeded);

document.addEventListener('turbo:load', function() {
  // Function to scroll smoothly to the bottom of the chat body with delay
  const scrollToBottomSmoothWithDelay = (delayInMilliseconds) => {
    const chatBody = document.querySelector('.chat-body');
    setTimeout(() => {
      if (chatBody) {
        chatBody.scroll({
          top: chatBody.scrollHeight,
          behavior: 'smooth'
        });
      }
    }, delayInMilliseconds);
  };

  // Scroll to bottom initially (optional, if you want to start at the bottom)
  scrollToBottomSmoothWithDelay(100); // Adjust delay time as needed (e.g., 100 milliseconds)

  // Watch for changes in the chat body content using MutationObserver
  const observeChatBodyChanges = () => {
    const chatBody = document.querySelector('.chat-body');
    if (!chatBody) return;

    const observer = new MutationObserver((mutations) => {
      mutations.forEach((mutation) => {
        if (mutation.type === 'childList') {
          scrollToBottomSmoothWithDelay(100); // Scroll to bottom smoothly immediately when new content is added
        }
      });
    });

    observer.observe(chatBody, { childList: true, subtree: true });
  };

  // Observe changes in chat body
  observeChatBodyChanges();
});
