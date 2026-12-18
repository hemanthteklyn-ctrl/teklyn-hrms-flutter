// Load the Maps JavaScript SDK only when the employee opens the office map.
let officeMapsLoad;
window.loadOfficeMap = function (key) {
  if (window.google?.maps?.Map) return Promise.resolve(true);
  if (!key) return Promise.resolve(false);
  if (officeMapsLoad) return officeMapsLoad;
  officeMapsLoad = new Promise(resolve => {
    const script = document.createElement('script');
    const timeout = setTimeout(() => finish(false), 12000);
    function finish(ok) {
      clearTimeout(timeout);
      if (!ok) { officeMapsLoad = undefined; script.remove(); }
      resolve(ok);
    }
    window.officeMapReady = () => finish(!!window.google?.maps?.Map);
    script.onerror = () => finish(false);
    const params = new URLSearchParams({key, loading: 'async', callback: 'officeMapReady'});
    script.src = 'https://maps.googleapis.com/maps/api/js?' + params;
    document.head.appendChild(script);
  });
  return officeMapsLoad;
};
