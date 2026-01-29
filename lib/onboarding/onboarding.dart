import 'package:disaster_management/features/auth/login.dart';
import 'package:flutter/material.dart';
import 'package:disaster_management/widgets/translated_text.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _pageIndex = 0;

  final List<Map<String, String>> onboardingData = [
    {
      "title": "Stay Prepared",
      "subtitle": "ResQ helps you stay alert and ready for any disaster by providing real-time alerts and safety guidance.",
      "image": "assets/images/onboarding_1.png",
    },
    {
      "title": "Find Safe Zones",
      "subtitle": "Locate nearby shelters, hospitals, and emergency points instantly during any crisis.",
      "image": "assets/images/onboarding_2.png",
    },
    {
      "title": "Get Help Fast",
      "subtitle": "Connect with authorities and request assistance directly through the ResQ app.",
      "image": "assets/images/onboarding_3.png",
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _controller,
                onPageChanged: (index) => setState(() => _pageIndex = index),
                itemCount: onboardingData.length,
                itemBuilder: (context, index) => OnboardContent(
                  image: onboardingData[index]["image"]!,
                  title: onboardingData[index]["title"]!,
                  subtitle: onboardingData[index]["subtitle"]!,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                onboardingData.length,
                    (index) => AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.all(4),
                  height: 8,
                  width: _pageIndex == index ? 24 : 8,
                  decoration: BoxDecoration(
                    color: _pageIndex == index ? Colors.redAccent : Colors.redAccent.withOpacity(0.3),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    if (_pageIndex == onboardingData.length - 1) {
                      Navigator.push(context, MaterialPageRoute(builder: (context) => LoginScreen(),));
                    } else {
                      _controller.nextPage(
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeInOut,
                      );
                    }
                  },
                  child: TranslatedText(
                    _pageIndex == onboardingData.length - 1 ? "Get Started" : "Next",
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

class OnboardContent extends StatelessWidget {
  final String image, title, subtitle;

  const OnboardContent({
    super.key,
    required this.image,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(image, height: 280),
          const SizedBox(height: 40),
          TranslatedText(
            title,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.redAccent),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TranslatedText(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
