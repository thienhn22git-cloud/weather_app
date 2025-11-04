import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';

// --- 1. Data Model ---
// A simple class to hold the weather data we care about.
class Weather {
  final double temperature;
  final double windSpeed;
  final int weatherCode;
  final String locationName; // We'll derive this or just use a generic term

  Weather({
    required this.temperature,
    required this.windSpeed,
    required this.weatherCode,
    this.locationName = "Current Location",
  });

  // Factory constructor to parse the JSON from Open-Meteo
  factory Weather.fromJson(Map<String, dynamic> json) {
    // The Open-Meteo API nests the data we want inside 'current_weather'
    final currentWeather = json['current_weather'];
    if (currentWeather == null) {
      throw Exception("Failed to parse weather data: 'current_weather' is missing.");
    }

    return Weather(
      temperature: currentWeather['temperature'] as double,
      windSpeed: currentWeather['windspeed'] as double,
      weatherCode: (currentWeather['weathercode'] as num).toInt(),
    );
  }
}

// --- 2. Main App Setup ---
void main() {
  runApp(const WeatherApp());
}

class WeatherApp extends StatelessWidget {
  const WeatherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Weather',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: const WeatherHomePage(),
    );
  }
}

// --- 3. Home Page (Stateful) ---
class WeatherHomePage extends StatefulWidget {
  const WeatherHomePage({super.key});

  @override
  State<WeatherHomePage> createState() => _WeatherHomePageState();
}

class _WeatherHomePageState extends State<WeatherHomePage> {
  // The FutureBuilder will listen to this Future
  late Future<Weather> _weatherFuture;

  @override
  void initState() {
    super.initState();
    // Start the process of fetching weather when the widget is first created
    _weatherFuture = _fetchWeatherForCurrentLocation();
  }

  // --- 4. Core Logic: Geolocation ---

  /// Prompts the user for location permission and fetches the current position.
  Future<Position> _getCurrentPosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    // Test if location services are enabled.
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      // Location services are not enabled don't continue
      return Future.error('Location services are disabled.');
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        // Permissions are denied, next time you could try
        // requesting permissions again (this is also where
        // Android's shouldShowRequestPermissionRationale
        // returned true. According to Android guidelines
        // your App should show an explanatory UI now.
        return Future.error('Location permissions are denied');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      // Permissions are denied forever, handle appropriately.
      return Future.error(
          'Location permissions are permanently denied, we cannot request permissions.');
    }

    // When we reach here, permissions are granted and we can
    // continue accessing the position of the device.
    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  // --- 5. Core Logic: HTTP & JSON Parsing ---

  /// Fetches weather data from the Open-Meteo API.
  Future<Weather> _fetchWeather(double latitude, double longitude) async {
    // Using Open-Meteo API - it's free and requires no API key.
    final String apiUrl =
        'https://api.open-meteo.com/v1/forecast?latitude=$latitude&longitude=$longitude&current_weather=true';

    final response = await http.get(Uri.parse(apiUrl));

    if (response.statusCode == 200) {
      // If the server returns a 200 OK response, parse the JSON.
      final Map<String, dynamic> jsonResponse = jsonDecode(response.body);
      return Weather.fromJson(jsonResponse);
    } else {
      // If the server did not return a 200 OK response,
      // throw an exception.
      throw Exception('Failed to load weather. Status code: ${response.statusCode}');
    }
  }

  // --- 6. Core Logic: Combining Futures ---

  /// A single function to chain location and weather fetching.
  /// The FutureBuilder will use this.
  Future<Weather> _fetchWeatherForCurrentLocation() async {
    try {
      // 1. Get position
      Position position = await _getCurrentPosition();

      // 2. Use position to fetch weather
      Weather weather = await _fetchWeather(position.latitude, position.longitude);
      
      return weather;
    } catch (e) {
      // If anything goes wrong (permissions denied, network error, etc.)
      // re-throw the error to be caught by the FutureBuilder.
      throw Exception('Failed to get weather: $e');
    }
  }

  /// Refreshes the weather data.
  void _refreshWeather() {
    setState(() {
      // Tell the FutureBuilder to re-run by assigning a new Future
      _weatherFuture = _fetchWeatherForCurrentLocation();
    });
  }

  // --- 7. UI: The Build Method ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Real-Time Weather'),
        actions: [
          // Refresh button
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshWeather,
          ),
        ],
      ),
      body: Center(
        // FutureBuilder handles the different states of the async operation
        child: FutureBuilder<Weather>(
          future: _weatherFuture,
          builder: (context, snapshot) {
            // State 1: Waiting for the Future to complete
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const CircularProgressIndicator();
            }
            
            // State 2: The Future completed with an error
            else if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  'Error: ${snapshot.error}',
                  style: const TextStyle(color: Colors.red, fontSize: 16),
                  textAlign: TextAlign.center,
                ),
              );
            }
            
            // State 3: The Future completed successfully with data
            else if (snapshot.hasData) {
              final weather = snapshot.data!;
              return WeatherDisplay(weather: weather);
            }
            
            // Default/Fallback state (shouldn't be reached in this logic)
            else {
              return const Text('Loading weather...');
            }
          },
        ),
      ),
    );
  }
}

// --- 8. UI: Weather Display Widget ---
class WeatherDisplay extends StatelessWidget {
  final Weather weather;

  const WeatherDisplay({super.key, required this.weather});

  /// Helper function to map WMO weather codes to icons.
  /// See: https://open-meteo.com/en/docs
  IconData _getWeatherIcon(int code) {
    switch (code) {
      case 0:
        return Icons.wb_sunny; // Clear sky
      case 1:
      case 2:
      case 3:
        return Icons.cloud; // Mainly clear, partly cloudy, overcast
      case 45:
      case 48:
        return Icons.foggy; // Fog (using a similar icon)
      case 51:
      case 53:
      case 55:
      case 56:
      case 57:
        return Icons.grain; // Drizzle
      case 61:
      case 63:
      case 65:
      case 66:
      case 67:
        return Icons.umbrella; // Rain
      case 71:
      case 73:
      case 75:
      case 77:
        return Icons.ac_unit; // Snow
      case 80:
      case 81:
      case 82:
        return Icons.beach_access; // Rain showers
      case 95:
      case 96:
      case 99:
        return Icons.thunderstorm; // Thunderstorm
      default:
        return Icons.cloud;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          weather.locationName,
          style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),
        Icon(
          _getWeatherIcon(weather.weatherCode),
          size: 100,
          color: Colors.blue.shade700,
        ),
        const SizedBox(height: 20),
        Text(
          '${weather.temperature}°C',
          style: textTheme.displayLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Text(
          'Wind: ${weather.windSpeed} km/h',
          style: textTheme.titleLarge?.copyWith(color: Colors.grey.shade700),
        ),
      ],
    );
  }
}
