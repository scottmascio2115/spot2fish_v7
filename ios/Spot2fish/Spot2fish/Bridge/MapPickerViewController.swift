import MapKit
import UIKit

/// Full-screen map with a fixed center pin and place search
/// (MKLocalSearchCompleter). "Done" hands back the map's center coordinate;
/// cancelling hands back nil so the form is left untouched.
final class MapPickerViewController: UIViewController {
    var initialCoordinate: CLLocationCoordinate2D?
    var onPick: ((CLLocationCoordinate2D?) -> Void)?

    private let mapView = MKMapView()
    private let pinView = UIImageView(image: UIImage(systemName: "mappin"))
    private let searchBar = UISearchBar()
    private let resultsTable = UITableView()
    private let completer = MKLocalSearchCompleter()
    private var results: [MKLocalSearchCompletion] = []
    private var picked = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Pick a Location"
        view.backgroundColor = .systemBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done, target: self, action: #selector(doneTapped)
        )

        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]

        layoutViews()

        if let initialCoordinate {
            let region = MKCoordinateRegion(
                center: initialCoordinate,
                latitudinalMeters: 5_000,
                longitudinalMeters: 5_000
            )
            mapView.setRegion(region, animated: false)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Swipe-down dismissal counts as a cancel.
        if !picked { onPick?(nil) }
    }

    private func layoutViews() {
        searchBar.placeholder = "Search for a place"
        searchBar.delegate = self

        mapView.showsUserLocation = true

        pinView.tintColor = .systemRed
        pinView.contentMode = .scaleAspectFit

        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.isHidden = true

        for subview in [searchBar, mapView, resultsTable, pinView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
        }
        view.addSubview(searchBar)
        view.addSubview(mapView)
        mapView.addSubview(pinView)
        view.addSubview(resultsTable)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            mapView.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // Pin tip sits on the map center: offset by half the symbol height.
            pinView.centerXAnchor.constraint(equalTo: mapView.centerXAnchor),
            pinView.centerYAnchor.constraint(equalTo: mapView.centerYAnchor, constant: -16),
            pinView.widthAnchor.constraint(equalToConstant: 32),
            pinView.heightAnchor.constraint(equalToConstant: 32),

            resultsTable.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            resultsTable.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            resultsTable.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            resultsTable.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func doneTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        picked = true
        onPick?(mapView.centerCoordinate)
        dismiss(animated: true)
    }

    @objc private func cancelTapped() {
        picked = true
        onPick?(nil)
        dismiss(animated: true)
    }
}

extension MapPickerViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            results = []
            resultsTable.isHidden = true
            resultsTable.reloadData()
        } else {
            completer.queryFragment = searchText
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}

extension MapPickerViewController: MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
        resultsTable.isHidden = results.isEmpty
        resultsTable.reloadData()
    }
}

extension MapPickerViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "result")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "result")
        let result = results[indexPath.row]
        cell.textLabel?.text = result.title
        cell.detailTextLabel?.text = result.subtitle
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        searchBar.resignFirstResponder()

        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: results[indexPath.row]))
        search.start { [weak self] response, _ in
            guard let self, let item = response?.mapItems.first else { return }
            self.resultsTable.isHidden = true
            let region = MKCoordinateRegion(
                center: item.placemark.coordinate,
                latitudinalMeters: 5_000,
                longitudinalMeters: 5_000
            )
            self.mapView.setRegion(region, animated: true)
        }
    }
}
