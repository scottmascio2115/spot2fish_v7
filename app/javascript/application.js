// Entry point for the build script in your package.json
import "@hotwired/turbo-rails"
import "./controllers"
import * as bootstrap from "bootstrap"
import "@fortawesome/fontawesome-free/js/all";

import $ from 'jquery';
window.jQuery = $;
window.$ = $;

import "./controllers"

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
};

document.addEventListener('turbo:load', function() {
  const frame = document.getElementById('new_spot');
  frame.addEventListener('turbo:frame-load', () => {
    if(document.getElementById('map'))
    {
      initMap();
    };
  });

  const chatBody = document.querySelector('.chat-body');

  // Function to scroll smoothly to the bottom of the chat body with delay
  function scrollToBottomSmoothWithDelay(delayInMilliseconds) {
    setTimeout(function() {
      chatBody.scroll({
        top: chatBody.scrollHeight,
        behavior: 'smooth'
      });
    }, delayInMilliseconds);
  }

  // Scroll to bottom initially (optional, if you want to start at the bottom)
  scrollToBottomSmoothWithDelay(100); // Adjust delay time as needed (e.g., 100 milliseconds)

  // Watch for changes in the chat body content using MutationObserver
  const observer = new MutationObserver(function(mutations) {
    mutations.forEach(function(mutation) {
      if (mutation.type === 'childList') {
        scrollToBottomSmoothWithDelay(100); // Scroll to bottom smoothly immediately when new content is added
      }
    });
  });

  // Configure the observer to watch for changes in chat body
  observer.observe(chatBody, { childList: true, subtree: true });
});

