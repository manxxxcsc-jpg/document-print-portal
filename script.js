document.addEventListener("DOMContentLoaded", function () {
  // Home page service slider
  const slides = document.querySelectorAll(".slide");
  let currentSlide = 0;

  if (slides.length > 0) {
    slides.forEach((slide, index) => {
      slide.style.display = index === 0 ? "block" : "none";
    });

    setInterval(() => {
      slides[currentSlide].style.display = "none";
      currentSlide = (currentSlide + 1) % slides.length;
      slides[currentSlide].style.display = "block";
    }, 3500);
  }

  // Mobile sidebar menu
  const menuButton = document.querySelector(".menu-toggle");
  const sidebar = document.querySelector(".sidebar");

  if (menuButton && sidebar) {
    menuButton.addEventListener("click", function () {
      sidebar.classList.toggle("active");
    });
  }

  // Close sidebar after selecting a link
  document.querySelectorAll(".sidebar a").forEach(link => {
    link.addEventListener("click", function () {
      if (sidebar) sidebar.classList.remove("active");
    });
  });
});
