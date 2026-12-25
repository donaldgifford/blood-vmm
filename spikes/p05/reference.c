// P05 C reference. Prints the same lines as the Blood probe so the two
// transcripts can be compared byte for byte. Verification only.

#include <fcntl.h>
#include <linux/kvm.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(void) {
  int kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC);
  if (kvm < 0) {
    perror("open /dev/kvm");
    return 1;
  }
  printf("api_version=%d\n", ioctl(kvm, KVM_GET_API_VERSION, 0));
  printf("cap_user_memory=%d\n", ioctl(kvm, KVM_CHECK_EXTENSION, KVM_CAP_USER_MEMORY));
  printf("cap_immediate_exit=%d\n", ioctl(kvm, KVM_CHECK_EXTENSION, KVM_CAP_IMMEDIATE_EXIT));
  printf("cap_nr_vcpus=%d\n", ioctl(kvm, KVM_CHECK_EXTENSION, KVM_CAP_NR_VCPUS));
  printf("run_mapping_size=%d\n", ioctl(kvm, KVM_GET_VCPU_MMAP_SIZE, 0));
  printf("kvm_cloexec=%s\n", (fcntl(kvm, F_GETFD) & FD_CLOEXEC) ? "true" : "false");
  int vm = ioctl(kvm, KVM_CREATE_VM, 0);
  printf("vm_fd_distinct=%s\n", (vm > 2 && vm != kvm) ? "true" : "false");
  close(vm);
  close(kvm);
  return 0;
}
