// Entry point for the build script in your package.json
import "@hotwired/turbo-rails"
import "./controllers"
import * as bootstrap from "bootstrap"
import "@fortawesome/fontawesome-free/js/all";

import $ from 'jquery';
window.jQuery = $;
window.$ = $;

import "./controllers"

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

function initMap() {
  var myLatLng = {lat: 26.709552148360842, lng: -82.26318349312675};

  map = new google.maps.Map(document.getElementById('map'), {
    center: myLatLng,
    zoom: 10,
    mapTypeId: 'hybrid'
  });

  previousMarker = new google.maps.Marker({
    position: myLatLng,
    map: map
  });

  $('#spot_lat').val(myLatLng.lat);
  $('#spot_long').val(myLatLng.lng);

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
    $('#spot_lat').val(position.lat());
    $('#spot_long').val(position.lng());

    $('#spot_lat').css("background-color","#C76969");
    $('#spot_long').css("background-color","#C76969");
    $('#spot_lat').css("color","#ffffff");
    $('#spot_long').css("color","#ffffff");

    setTimeout(function(){
      $('#spot_lat').css("background-color","#ffffff");
      $('#spot_long').css("background-color","#ffffff");
      $('#spot_lat').css("color","black");
      $('#spot_long').css("color","black");
    },300);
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

document.addEventListener('turbo:load', function() {
  // Function to initialize map if #map element exists and Google Maps is loaded
  const initMapIfNeeded = () => {
    const mapElement = document.getElementById('map');
    if (mapElement && typeof google !== 'undefined' && google.maps) {
      initMap();
    }
  };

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

  // Init map if new_spot frame is loaded
  const newSpotFrame = document.getElementById('new_spot');
  if (newSpotFrame) {
    newSpotFrame.addEventListener('turbo:frame-load', initMapIfNeeded);
  }

  // Observe changes in chat body
  observeChatBodyChanges();
});
